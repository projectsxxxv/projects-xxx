"use strict";

const DEFAULT_SUPABASE_URL = "https://xbwiqyuqzaqeoccdekfu.supabase.co";
const DEFAULT_PUBLISHABLE_KEY = "sb_publishable_ge8gCuUCEwTpu6vATQJmzw_Bsacdy7a";

function supabaseConfig(publicRead = false) {
  const rawUrl = String(process.env.SUPABASE_URL || DEFAULT_SUPABASE_URL).trim();
  const apiKey = publicRead
    ? String(process.env.SUPABASE_PUBLISHABLE_KEY || DEFAULT_PUBLISHABLE_KEY).trim()
    : String(process.env.SUPABASE_SECRET_KEY || process.env.SUPABASE_SERVICE_ROLE_KEY || "").trim();
  if (!rawUrl || !apiKey) {
    const error = new Error("Supabase ainda não está conectado neste projeto.");
    error.statusCode = 503;
    throw error;
  }

  let parsed;
  try { parsed = new URL(rawUrl); }
  catch {
    const error = new Error("A URL do Supabase está inválida.");
    error.statusCode = 503;
    throw error;
  }
  const localHttp = parsed.protocol === "http:" && ["localhost", "127.0.0.1"].includes(parsed.hostname);
  if (parsed.protocol !== "https:" && !localHttp) {
    const error = new Error("A URL do Supabase precisa usar HTTPS.");
    error.statusCode = 503;
    throw error;
  }
  return { baseUrl: parsed.origin, apiKey };
}

function isSupabaseConfigured() {
  try { supabaseConfig(); return true; }
  catch { return false; }
}

async function supabaseRequest(path, options = {}) {
  const { baseUrl, apiKey } = supabaseConfig(options.public === true);
  const endpoint = new URL(`/rest/v1/${String(path).replace(/^\/+/, "")}`, baseUrl);
  const headers = {
    Accept: "application/json",
    apikey: apiKey,
  };
  // O novo secret key é opaco e vai somente no apikey. A chave legada service_role é JWT.
  if (!apiKey.startsWith("sb_secret_")) headers.Authorization = `Bearer ${apiKey}`;
  if (options.body !== undefined) headers["Content-Type"] = "application/json";
  if (options.prefer) headers.Prefer = options.prefer;

  const response = await fetch(endpoint, {
    method: options.method || "GET",
    headers,
    body: options.body === undefined ? undefined : JSON.stringify(options.body),
    cache: "no-store",
    signal: AbortSignal.timeout(options.timeoutMs || 12000),
  });
  const raw = await response.text();
  let data = null;
  if (raw) {
    try { data = JSON.parse(raw); }
    catch { data = null; }
  }

  if (!response.ok) {
    const error = new Error("A solicitação ao banco Supabase falhou.");
    error.databaseErrorCode = data && typeof data === "object" ? data.code : undefined;
    error.statusCode = response.status >= 500 || response.status === 401 || response.status === 403
      ? 503
      : response.status === 404 ? 404 : 409;
    console.error("Supabase API request failed:", response.status, endpoint.pathname);
    throw error;
  }
  return data;
}

module.exports = { isSupabaseConfigured, supabaseRequest };
