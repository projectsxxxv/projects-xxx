"use strict";

const { isSupabaseConfigured } = require("../lib/server/supabase");

module.exports = function handler(req, res) {
  res.setHeader("Content-Type", "application/json; charset=utf-8");
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Content-Type-Options", "nosniff");
  if (req.method !== "GET") {
    res.setHeader("Allow", "GET");
    res.statusCode = 405;
    return res.end(JSON.stringify({ error: "Método não permitido." }));
  }
  const supabaseConfigured = isSupabaseConfigured();
  const pixVaultConfigured = Boolean(process.env.PIXVAULT_TOKEN && process.env.PIXVAULT_CLIENT_ID);
  res.statusCode = 200;
  return res.end(JSON.stringify({
    status: "ok",
    storage: supabaseConfigured ? "supabase" : "unconfigured",
    supabaseConfigured,
    pixVaultConfigured,
    checkoutReady: supabaseConfigured && pixVaultConfigured,
  }));
};
