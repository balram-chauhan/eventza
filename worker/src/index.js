// Eventza proxy: keeps the Gemini API key off the phones.
// The app sends the same body it would send to Gemini; this adds the key.
//
// Secrets (set with `wrangler secret put`, never committed):
//   GEMINI_API_KEY  your Google AI Studio key
//   APP_TOKEN       any long random string; also baked into the app build
// Optional var: MODEL (default gemini-flash-latest)

const MAX_BODY_BYTES = 8 * 1024 * 1024;

export default {
  async fetch(request, env) {
    if (request.method !== "POST") {
      return new Response("Not found", { status: 404 });
    }
    if (request.headers.get("x-eventza-token") !== env.APP_TOKEN) {
      return new Response("Unauthorized", { status: 401 });
    }
    const length = Number(request.headers.get("content-length") || 0);
    if (length > MAX_BODY_BYTES) {
      return new Response("Image too large", { status: 413 });
    }
    if (env.LIMITER) {
      const ip = request.headers.get("cf-connecting-ip") || "unknown";
      const { success } = await env.LIMITER.limit({ key: ip });
      if (!success) return new Response("Too many requests", { status: 429 });
    }

    const model = env.MODEL || "gemini-flash-latest";
    const upstream = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "x-goog-api-key": env.GEMINI_API_KEY,
        },
        body: request.body,
      },
    );
    return new Response(upstream.body, {
      status: upstream.status,
      headers: { "content-type": "application/json" },
    });
  },
};
