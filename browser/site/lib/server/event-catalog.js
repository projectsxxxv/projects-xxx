"use strict";

const { supabaseRequest } = require("./supabase");

const EVENT_SELECT = [
  "id", "slug", "title", "artist", "venue", "city", "address", "short_address", "instagram",
  "event_date", "event_time", "day_of_week", "description", "full_description", "min_age",
  "media", "page_content",
  "sections:event_sections(id,name,display_order,tickets:ticket_types(id,title,batch,price_cents,fee_cents,display_order,status,max_per_order))",
  "checkout:event_checkout_settings(coupon_code,discount_basis_points,pix_only,insurance_cents,max_tickets_per_order)",
].join(",");

async function loadEventRows(slug) {
  const query = new URLSearchParams({
    select: EVENT_SELECT,
    status: "eq.published",
    sales_enabled: "eq.true",
    order: "event_date.asc",
    limit: slug ? "1" : "100",
  });
  if (slug) query.set("slug", `eq.${slug}`);
  return (await supabaseRequest(`events?${query.toString()}`, { public: true })) || [];
}

function displayDate(value) {
  const date = String(value || "").slice(0, 10);
  const parts = date.split("-");
  return parts.length === 3 ? `${parts[2]}/${parts[1]}/${parts[0]}` : "";
}

function displayTime(value) {
  const time = String(value || "").slice(0, 5);
  return /^\d{2}:\d{2}$/.test(time) ? `${time}H` : time;
}

function publicEvent(row) {
  const page = row.page_content && typeof row.page_content === "object" ? row.page_content : {};
  const media = row.media && typeof row.media === "object" ? row.media : {};
  const checkoutRow = Array.isArray(row.checkout) ? row.checkout[0] : row.checkout || {};
  const sections = [...(row.sections || [])]
    .sort((a, b) => Number(a.display_order) - Number(b.display_order))
    .map((section) => ({
      name: section.name,
      tickets: [...(section.tickets || [])]
        .filter((ticket) => ticket.status === "active")
        .sort((a, b) => Number(a.display_order) - Number(b.display_order))
        .map((ticket) => ({
          id: ticket.id,
          title: ticket.title,
          batch: ticket.batch,
          priceCents: Number(ticket.price_cents),
          feeCents: Number(ticket.fee_cents),
          maxPerOrder: Number(ticket.max_per_order),
        })),
    }));

  return {
    ...page,
    ...media,
    id: row.id,
    slug: row.slug,
    title: row.title,
    artist: row.artist,
    venue: row.venue,
    city: row.city,
    address: row.address,
    shortAddress: row.short_address,
    instagram: row.instagram,
    date: displayDate(row.event_date),
    time: displayTime(row.event_time),
    dayOfWeek: row.day_of_week,
    description: row.description,
    fullDescription: row.full_description,
    minAge: Number(row.min_age),
    sections,
    checkout: {
      couponCode: checkoutRow.coupon_code || "",
      discountPercent: Number(checkoutRow.discount_basis_points || 0) / 10000,
      pixOnly: checkoutRow.pix_only !== false,
      insuranceCents: Number(checkoutRow.insurance_cents || 0),
      maxTicketsPerOrder: Number(checkoutRow.max_tickets_per_order || 10),
    },
  };
}

async function loadPublicCatalog() {
  const rows = await loadEventRows();
  return { events: rows.map(publicEvent) };
}

async function loadPublicEvent(slug) {
  const rows = await loadEventRows(String(slug || ""));
  return rows.length ? publicEvent(rows[0]) : null;
}

module.exports = { loadPublicCatalog, loadPublicEvent };
