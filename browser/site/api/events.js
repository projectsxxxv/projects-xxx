"use strict";

const { loadPublicCatalog } = require("../lib/server/event-catalog");

module.exports = async function handler(req, res) {
  res.setHeader("Content-Type", "application/json; charset=utf-8");
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Content-Type-Options", "nosniff");
  if (req.method !== "GET") {
    res.setHeader("Allow", "GET");
    res.statusCode = 405;
    return res.end(JSON.stringify({ error: "Método não permitido." }));
  }
  try {
    const catalog = await loadPublicCatalog();
    res.statusCode = 200;
    return res.end(JSON.stringify(catalog));
  } catch (error) {
    console.error("Event catalog request failed:", error.message);
    res.statusCode = 503;
    return res.end(JSON.stringify({ error: "Não foi possível carregar os eventos agora." }));
  }
};
