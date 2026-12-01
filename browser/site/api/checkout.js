"use strict";

const crypto = require("node:crypto");
const { supabaseRequest } = require("../lib/server/supabase");
const { loadPublicEvent } = require("../lib/server/event-catalog");

function json(res, status, body) {
  res.statusCode = status;
  res.setHeader("Content-Type", "application/json; charset=utf-8");
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Content-Type-Options", "nosniff");
  res.end(JSON.stringify(body));
}

function appError(message, statusCode) {
  return Object.assign(new Error(message), { statusCode });
}

function gatewayConfig() {
  const token = process.env.PIXVAULT_TOKEN;
  const clientId = process.env.PIXVAULT_CLIENT_ID;
  if (!token || !clientId) throw appError("PixVault ainda não está conectado neste projeto.", 503);
  return {
    token,
    clientId,
    createUrl: process.env.PIXVAULT_API_URL || "https://pixvault.one/api/v1/payments/pix",
    statusUrl: process.env.PIXVAULT_STATUS_URL || "",
  };
}

function gatewayHeaders(config) {
  return {
    Accept: "application/json",
    Authorization: "Bearer " + config.token,
    "Content-Type": "application/json",
    "x-client-id": config.clientId,
  };
}

function gatewayCreateBody(url, orderId, details) {
  const customer = {
    name: details.customer.name,
    email: details.customer.email,
    phone: details.customer.phone,
    document: { number: details.customer.cpf, type: "CPF" },
  };
  if (/\/charge(?:\?|$)/i.test(url)) {
    return { amount: details.amountCents / 100, method: "pix", customer, external_reference: orderId };
  }
  return {
    paymentMethod: "pix",
    amount: details.amountCents,
    customer,
    items: [{
      title: details.event.title + " — " + details.quantityTotal + " ingresso(s)",
      unitPrice: details.amountCents,
      quantity: 1,
      tangible: false,
    }],
    externalReference: orderId,
  };
}

function findField(value, keys, depth = 0) {
  if (!value || typeof value !== "object" || depth > 5) return undefined;
  for (const key of keys) if (value[key] !== undefined && value[key] !== null && value[key] !== "") return value[key];
  for (const key of ["data", "transaction", "payment", "result"]) {
    const found = findField(value[key], keys, depth + 1);
    if (found !== undefined) return found;
  }
  return undefined;
}

function statusEndpoint(config, providerId) {
  if (config.statusUrl) return config.statusUrl.replace("{id}", encodeURIComponent(providerId));
  const url = new URL(config.createUrl);
  url.pathname = url.pathname.replace(/\/(?:payments\/pix|charge)\/?$/i, "").replace(/\/$/, "") + "/transactions/" + encodeURIComponent(providerId);
  url.search = "";
  return url.toString();
}

function toCents(value, key, config) {
  if (value === undefined || value === null || value === "") return null;
  const raw = String(value).trim();
  const number = Number(raw);
  if (!Number.isFinite(number) || number < 0) return null;
  if (/cents/i.test(key)) return Math.round(number);
  if (/^\d+\.\d{1,2}$/.test(raw) || /\/charge(?:\?|$)/i.test(config.createUrl)) return Math.round(number * 100);
  return Math.round(number);
}

function amountFromStatus(payload, config) {
  for (const key of ["amount_cents", "amountCents", "amount", "amount_gross", "value"]) {
    const value = findField(payload, [key]);
    if (value !== undefined) return toCents(value, key, config);
  }
  return null;
}

function validCpf(value) {
  const cpf = String(value || "").replace(/\D/g, "");
  if (cpf.length !== 11 || /^([0-9])\1{10}$/.test(cpf)) return false;
  for (let digit = 9; digit < 11; digit += 1) {
    let sum = 0;
    for (let index = 0; index < digit; index += 1) sum += Number(cpf[index]) * ((digit + 1) - index);
    const check = (sum * 10) % 11;
    if (Number(cpf[digit]) !== (check === 10 ? 0 : check)) return false;
  }
  return true;
}

function resolveOrder(event, items, customer, options = {}) {
  if (!event) throw appError("Evento indisponível.", 400);
  if (!Array.isArray(items) || items.length < 1 || items.length > 20) {
    throw appError("Selecione ao menos um ingresso.", 400);
  }

  const ticketById = new Map();
  for (const section of event.sections || []) {
    for (const ticket of section.tickets || []) ticketById.set(ticket.id, { section, ticket });
  }

  let quantityTotal = 0;
  let originalAmountCents = 0;
  const lines = [];
  const seen = new Set();
  for (const item of items) {
    const ticketId = String(item && item.ticketId || "");
    const quantity = Number(item && item.quantity);
    const found = ticketById.get(ticketId);
    const maxForType = found ? Number(found.ticket.maxPerOrder || 5) : 0;
    if (!found || !Number.isInteger(quantity) || quantity < 1 || quantity > maxForType || seen.has(ticketId)) {
      throw appError("A seleção de ingressos é inválida.", 400);
    }
    seen.add(ticketId);
    quantityTotal += quantity;
    const maxForOrder = Number(event.checkout && event.checkout.maxTicketsPerOrder) || 10;
    if (quantityTotal > maxForOrder) throw appError("O limite por pedido é de " + maxForOrder + " ingressos.", 400);

    const unitPriceCents = Number(found.ticket.priceCents);
    const feeCents = Number(found.ticket.feeCents);
    const unitCents = unitPriceCents + feeCents;
    if (!Number.isSafeInteger(unitCents) || unitCents < 1) {
      throw appError("O preço de um ingresso está configurado incorretamente.", 500);
    }
    originalAmountCents += unitCents * quantity;
    lines.push({
      ticketId,
      title: found.ticket.title,
      section: found.section.name,
      batch: found.ticket.batch || "",
      quantity,
      unitPriceCents,
      feeCents,
    });
  }

  const checkout = event.checkout || {};
  const couponCode = String(checkout.couponCode || "").trim().toUpperCase() || null;
  const discountPercent = Number(checkout.discountPercent);
  const discountRate = Number.isFinite(discountPercent) ? Math.min(1, Math.max(0, discountPercent)) : 0;
  const discountCents = Math.round(originalAmountCents * discountRate);
  const insuranceUnitCents = Number.isSafeInteger(Number(checkout.insuranceCents))
    ? Number(checkout.insuranceCents) : 0;
  const insuranceCents = options.insurance === true ? insuranceUnitCents : 0;
  const amountCents = originalAmountCents - discountCents + insuranceCents;
  if (!Number.isSafeInteger(amountCents) || amountCents < 100) {
    throw appError("Valor inválido para geração de pagamento Pix.", 400);
  }

  const name = String(customer && customer.name || "").trim();
  const email = String(customer && customer.email || "").trim().toLowerCase();
  const cpf = String(customer && customer.cpf || "").replace(/\D/g, "");
  const phone = String(customer && customer.phone || "").replace(/\D/g, "");
  if (name.length < 3 || name.length > 120 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
      || email.length > 180 || !validCpf(cpf) || phone.length < 10 || phone.length > 13) {
    throw appError("Confira nome, e-mail, CPF e celular.", 400);
  }
  return {
    event,
    lines,
    originalAmountCents,
    discountCents,
    insuranceCents,
    coupon: couponCode,
    amountCents,
    quantityTotal,
    customer: { name, email, cpf, phone },
  };
}

async function readBody(req) {
  if (req.body && typeof req.body === "object") return req.body;
  if (typeof req.body === "string") {
    try { return JSON.parse(req.body || "{}"); }
    catch { throw appError("JSON inválido.", 400); }
  }
  const chunks = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > 32 * 1024) throw appError("A solicitação excede o limite.", 413);
    chunks.push(chunk);
  }
  try { return JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}"); }
  catch { throw appError("JSON inválido.", 400); }
}

function updateOrder(id, updates) {
  const query = new URLSearchParams({ id: "eq." + id });
  return supabaseRequest("orders?" + query.toString(), {
    method: "PATCH",
    body: { ...updates, updated_at: new Date().toISOString() },
    prefer: "return=minimal",
  });
}

async function createOrder(req, res) {
  const body = await readBody(req);
  const event = await loadPublicEvent(body.eventSlug);
  const details = resolveOrder(event, body.items, body.customer, { insurance: Boolean(body.insurance) });
  const config = gatewayConfig();
  const id = crypto.randomUUID();
  const accessToken = crypto.randomBytes(32).toString("base64url");
  const accessHash = crypto.createHash("sha256").update(accessToken).digest("hex");

  await supabaseRequest("rpc/create_checkout_order", {
    method: "POST",
    body: {
      p_order: {
        id,
        event_id: event.id,
        access_token_hash: accessHash,
        buyer_name: details.customer.name,
        buyer_email: details.customer.email,
        buyer_phone: details.customer.phone,
        insurance_amount_cents: details.insuranceCents,
        coupon_code: details.coupon,
      },
      p_items: details.lines.map((line) => ({
        ticket_type_id: line.ticketId,
        quantity: line.quantity,
        unit_price_cents: line.unitPriceCents,
        fee_cents: line.feeCents,
      })),
    },
  });

  try {
    const upstream = await fetch(config.createUrl, {
      method: "POST",
      headers: { ...gatewayHeaders(config), "Idempotency-Key": id },
      body: JSON.stringify(gatewayCreateBody(config.createUrl, id, details)),
      signal: AbortSignal.timeout(15000),
    });
    const payload = await upstream.json().catch(() => null);
    if (!upstream.ok || !payload) throw new Error("A API do PixVault recusou ou não respondeu à cobrança.");
    const pixCode = findField(payload, ["pix_code", "pix_key", "copy_paste", "emv", "qrcode", "qr_code"]);
    const providerId = findField(payload, ["uuid", "transaction_id", "transactionId", "id"]);
    if (!pixCode || !providerId) throw new Error("O PixVault não retornou o código Pix e o identificador da cobrança.");

    await updateOrder(id, {
      provider_charge_id: String(providerId),
      pix_code: String(pixCode),
      status: "pending",
    });
    return json(res, 201, {
      orderId: id,
      accessToken,
      eventTitle: details.event.title,
      originalAmountCents: details.originalAmountCents,
      discountCents: details.discountCents,
      insuranceCents: details.insuranceCents,
      coupon: details.coupon,
      amountCents: details.amountCents,
      pixCode: String(pixCode),
      status: "pending",
    });
  } catch (error) {
    try { await updateOrder(id, { status: "gateway_error" }); } catch {}
    console.error("PixVault create failed:", error.message);
    return json(res, 502, {
      error: "Não foi possível confirmar a cobrança com o PixVault. Nenhum ingresso foi emitido. Se o banco mostrar um débito, procure o suporte antes de tentar novamente.",
    });
  }
}

function orderQuery(id) {
  const query = new URLSearchParams({
    select: "id,access_token_hash,event_id,event_slug,event_title,event_date,buyer_name,buyer_email,buyer_phone,original_amount_cents,discount_amount_cents,insurance_amount_cents,coupon_code,amount_cents,provider_charge_id,pix_code,status,created_at,updated_at,paid_at",
    id: "eq." + id,
    limit: "1",
  });
  return query.toString();
}

async function authorizedOrder(req, orderId) {
  if (!/^[0-9a-f-]{36}$/i.test(orderId)) return null;
  const rows = await supabaseRequest("orders?" + orderQuery(orderId));
  const order = Array.isArray(rows) ? rows[0] : null;
  if (!order) return null;
  const match = String(req.headers.authorization || "").match(/^Bearer\s+(.+)$/i);
  if (!match || !order.access_token_hash) return null;
  const supplied = crypto.createHash("sha256").update(match[1]).digest();
  const expected = Buffer.from(order.access_token_hash, "hex");
  if (supplied.length !== expected.length || !crypto.timingSafeEqual(supplied, expected)) return null;
  return order;
}

function displayDate(value) {
  const date = String(value || "").slice(0, 10);
  const parts = date.split("-");
  return parts.length === 3 ? parts[2] + "/" + parts[1] + "/" + parts[0] : "";
}

async function storedTickets(orderId) {
  const query = new URLSearchParams({
    select: "id,code,title,event_title,event_date,issued_at",
    order_id: "eq." + orderId,
    order: "issued_at.asc",
  });
  const rows = await supabaseRequest("tickets?" + query.toString());
  return (rows || []).map((ticket) => ({
    id: ticket.id,
    code: ticket.code,
    title: ticket.title,
    eventTitle: ticket.event_title,
    eventDate: displayDate(ticket.event_date),
    issuedAt: ticket.issued_at,
  }));
}

async function confirmPayment(order, paidAmountCents) {
  if (paidAmountCents === null || paidAmountCents !== Number(order.amount_cents)) {
    const mismatch = await supabaseRequest("rpc/confirm_paid_order", {
      method: "POST",
      body: {
        p_order_id: order.id,
        p_paid_amount_cents: Number.isInteger(paidAmountCents) ? paidAmountCents : -1,
        p_tickets: [],
      },
    });
    return { status: mismatch && mismatch.status || "paid_unverified", tickets: [] };
  }

  const query = new URLSearchParams({
    select: "ticket_type_id,quantity",
    order_id: "eq." + order.id,
  });
  const items = await supabaseRequest("order_items?" + query.toString());
  const ticketRows = [];
  for (const line of items || []) {
    for (let index = 0; index < Number(line.quantity); index += 1) {
      ticketRows.push({
        id: crypto.randomUUID(),
        code: crypto.randomBytes(16).toString("hex").toUpperCase(),
        ticketTypeId: line.ticket_type_id,
      });
    }
  }
  const result = await supabaseRequest("rpc/confirm_paid_order", {
    method: "POST",
    body: {
      p_order_id: order.id,
      p_paid_amount_cents: paidAmountCents,
      p_tickets: ticketRows,
    },
  });
  return {
    status: result && result.status || "paid_unverified",
    tickets: result && Array.isArray(result.tickets) ? result.tickets : [],
  };
}

function statusResponse(order, status, tickets = []) {
  return {
    orderId: order.id,
    status,
    originalAmountCents: order.original_amount_cents ?? order.amount_cents,
    discountCents: order.discount_amount_cents ?? 0,
    insuranceCents: order.insurance_amount_cents ?? 0,
    coupon: order.coupon_code || "NOPIX",
    amountCents: order.amount_cents,
    pixCode: order.pix_code,
    tickets,
  };
}

async function orderStatus(req, res) {
  const url = new URL(req.url, "https://local.invalid");
  const orderId = String(req.query && req.query.orderId || url.searchParams.get("orderId") || "");
  const order = await authorizedOrder(req, orderId);
  if (!order) return json(res, 404, { error: "Pedido não encontrado." });

  if (order.status === "paid") {
    return json(res, 200, statusResponse(order, "paid", await storedTickets(order.id)));
  }
  if (["gateway_error", "failed", "expired", "cancelled", "paid_unverified"].includes(order.status)) {
    return json(res, 200, statusResponse(order, order.status));
  }
  if (!order.provider_charge_id) return json(res, 202, statusResponse(order, "pending"));

  const config = gatewayConfig();
  try {
    const upstream = await fetch(statusEndpoint(config, order.provider_charge_id), {
      headers: { Accept: "application/json", Authorization: "Bearer " + config.token, "x-client-id": config.clientId },
      signal: AbortSignal.timeout(12000),
      cache: "no-store",
    });
    const payload = await upstream.json().catch(() => null);
    if (!upstream.ok || !payload) throw new Error("A consulta de pagamento falhou.");
    const remoteStatus = String(findField(payload, ["status", "payment_status", "paymentStatus"]) || "pending").toLowerCase();

    if (["approved", "paid", "completed", "success", "succeeded"].includes(remoteStatus)) {
      const paidAmount = amountFromStatus(payload, config);
      const confirmation = await confirmPayment(order, paidAmount);
      return json(res, 200, statusResponse(order, confirmation.status, confirmation.tickets));
    }

    if (["expired", "failed", "cancelled", "canceled", "rejected"].includes(remoteStatus)) {
      const finalStatus = remoteStatus === "canceled" ? "cancelled" : remoteStatus;
      await updateOrder(order.id, { status: finalStatus });
      return json(res, 200, statusResponse(order, finalStatus));
    }
    return json(res, 200, statusResponse(order, "pending"));
  } catch (error) {
    console.error("PixVault status check failed:", error.message);
    return json(res, 502, { error: "Não foi possível consultar o pagamento agora." });
  }
}

module.exports = async function handler(req, res) {
  try {
    if (req.method === "POST") return await createOrder(req, res);
    if (req.method === "GET") return await orderStatus(req, res);
    res.setHeader("Allow", "GET, POST");
    return json(res, 405, { error: "Método não permitido." });
  } catch (error) {
    const status = Number(error.statusCode) || 500;
    if (status >= 500) console.error("Checkout API error:", error.message);
    const message = error.databaseErrorCode
      ? "O evento ou os ingressos foram atualizados. Revise a seleção e tente novamente."
      : status < 500 ? error.message : "Não foi possível processar o pedido agora.";
    return json(res, status, { error: message });
  }
};
