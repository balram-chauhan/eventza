# Eventza proxy (Cloudflare Worker)

Holds the Gemini API key so family members never see or enter it.

```bash
cd worker
npm install -g wrangler        # once
wrangler login
wrangler secret put GEMINI_API_KEY   # paste your key at the prompt
wrangler secret put APP_TOKEN        # paste a long random string (openssl rand -hex 24)
wrangler deploy                      # prints https://eventza-proxy.<you>.workers.dev
```

Build the app against it:

```bash
flutter run --dart-define=EVENTZA_API_URL=https://eventza-proxy.<you>.workers.dev \
            --dart-define=EVENTZA_APP_TOKEN=<the same APP_TOKEN>
```

Note: the APP_TOKEN ships inside the app, so it deters casual abuse but is not
a true secret. Your Gemini key never leaves the worker. Set a spending/quota cap
on the key in Google AI Studio as the real backstop.
