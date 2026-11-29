// Eventza proxy: keeps the Gemini API key off the phones.
// The app sends the same body it would send to Gemini; this adds the key.
//
// Secrets (set with `wrangler secret put`, never committed):
//   GEMINI_API_KEY  your Google AI Studio key
//   APP_TOKEN       any long random string; also baked into the app build
// Var MODELS: comma-separated models, tried in order. If one is overloaded
// (503/429/5xx) or unavailable (404), the next one is tried.

const MAX_BODY_BYTES = 8 * 1024 * 1024;
const FALLBACK_STATUSES = new Set([404, 429, 500, 502, 503, 504]);

export default {
  async fetch(request, env) {
    if (request.method !== "POST") {
      return new Response("Not found", { status: 404 });
    }
    if (request.headers.get("x-eventza-token") !== env.APP_TOKEN) {
      return new Response("Unauthorized", { status: 401 });
    }
    if (env.LIMITER) {
      const ip = request.headers.get("cf-connecting-ip") || "unknown";
      const { success } = await env.LIMITER.limit({ key: ip });
      if (!success) return new Response("Too many requests", { status: 429 });
    }

    const body = await request.arrayBuffer();
    if (body.byteLength > MAX_BODY_BYTES) {
      return new Response("Image too large", { status: 413 });
    }

    const models = (env.MODELS || env.MODEL || "gemini-flash-latest,gemini-flash-lite-latest")
      .split(",")
      .map((m) => m.trim())
      .filter(Boolean);

    let last;
    for (const model of models) {
      const res = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
        {
          method: "POST",
          headers: {
            "content-type": "application/json",
            "x-goog-api-key": env.GEMINI_API_KEY,
          },
          body,
        },
      );
      if (res.ok || !FALLBACK_STATUSES.has(res.status)) {
        return new Response(res.body, {
          status: res.status,
          headers: { "content-type": "application/json" },
        });
      }
      last = res;
    }
    return new Response(last.body, {
      status: last.status,
      headers: { "content-type": "application/json" },
    });
  },
};
