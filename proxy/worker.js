// OmniChat proxy for Cloudflare Workers.
// Keeps your AI provider API key on the server, so it never ships in the app.
//
// Deploy:
//   npm create cloudflare@latest omnichat-proxy   (choose "Hello World" Worker)
//   replace src/index.js with this file
//   npx wrangler secret put UPSTREAM_KEY        # your OpenAI / Anthropic / Gemini key
//   npx wrangler secret put APP_TOKEN           # any random string; the app sends it
//   npx wrangler deploy
//
// Then in Flutter:
//   OpenAIProvider(
//     baseUrl: 'https://omnichat-proxy.<you>.workers.dev/v1',
//     headers: {'x-app-token': '<APP_TOKEN>'},
//   )
//
// Set UPSTREAM to switch providers (default OpenAI):
//   https://api.openai.com            -> OpenAIProvider
//   https://api.anthropic.com         -> AnthropicProvider
//   https://generativelanguage.googleapis.com -> GeminiProvider

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'POST, OPTIONS',
  'access-control-allow-headers': '*',
};

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') return new Response(null, { headers: CORS });
    if (request.method !== 'POST') return new Response('Method not allowed', { status: 405, headers: CORS });
    if (env.APP_TOKEN && request.headers.get('x-app-token') !== env.APP_TOKEN) {
      return new Response('Unauthorized', { status: 401, headers: CORS });
    }

    const upstream = env.UPSTREAM || 'https://api.openai.com';
    const url = new URL(request.url);
    const headers = new Headers(request.headers);
    headers.delete('x-app-token');
    headers.delete('host');

    // Attach the secret key the way each provider expects it.
    if (upstream.includes('anthropic')) {
      headers.set('x-api-key', env.UPSTREAM_KEY);
    } else if (upstream.includes('googleapis')) {
      headers.set('x-goog-api-key', env.UPSTREAM_KEY);
    } else {
      headers.set('authorization', `Bearer ${env.UPSTREAM_KEY}`);
    }

    const response = await fetch(upstream + url.pathname + url.search, {
      method: 'POST',
      headers,
      body: request.body,
    });
    // Stream the reply straight through.
    const out = new Headers(response.headers);
    for (const [k, v] of Object.entries(CORS)) out.set(k, v);
    return new Response(response.body, { status: response.status, headers: out });
  },
};
