// Reference merchant server for the Wio Pay Flutter SDK.
//
// Holds the Wio Pay credentials and gives the app only a short-lived token.
// Credentials come from the environment and are never sent to the app.
//
//   WIOPAY_USERNAME=... WIOPAY_API_KEY=... node server.js
//
// Env:
//   WIOPAY_USERNAME   merchant username (required)
//   WIOPAY_API_KEY    merchant API key (required)
//   WIOPAY_BASE_URL   default http://localhost:3000/api/uat
//   PORT              default 4100 (4000 is used by wio-ecom-demo)
//   HOST              interface to listen on (default 127.0.0.1: this machine
//                     only — the server issues tokens without app-user auth)
//   TOKEN_TTL_SECONDS how long the app may reuse a token (default 300)
//   ALLOWED_ORIGIN    comma-separated CORS origins for Flutter web
//                     (default http://localhost:5050,http://127.0.0.1:5050)

const http = require('http');

function requireEnv(name) {
  const v = process.env[name];
  if (!v) {
    console.error(`Missing required env var ${name}`);
    process.exit(1);
  }
  return v;
}

const USERNAME = requireEnv('WIOPAY_USERNAME');
const API_KEY = requireEnv('WIOPAY_API_KEY');
const BASE_URL = (process.env.WIOPAY_BASE_URL || 'http://localhost:3000/api/uat').replace(/\/+$/, '');
const PORT = Number(process.env.PORT || 4100);
const HOST = process.env.HOST || '127.0.0.1';
const TTL = Number(process.env.TOKEN_TTL_SECONDS || 300);
const ALLOWED_ORIGINS = new Set(
  (process.env.ALLOWED_ORIGIN || 'http://localhost:5050,http://127.0.0.1:5050')
    .split(',')
    .map((o) => o.trim().replace(/\/+$/, ''))
    .filter(Boolean),
);

// TODO(merchant): replace with your real app-user authentication.
function isAuthorizedAppUser(req) {
  return true;
}

// ── Orders (demo) ─────────────────────────────────────────────────────────
// A real merchant uses its own order database and computes the amount on the
// server. This in-memory book only exists so the sample can verify payments
// against amounts the SERVER recorded, never against what the app claims.
const MAX_ORDERS = 1000;
const orders = new Map(); // appUtr -> { appUtr, amountMinor, currency, createdAt }

const APP_UTR = /^[A-Za-z0-9._-]{5,25}$/;
const TXN_UTR = /^[A-Za-z0-9_]{5,64}$/;
const CURRENCY = /^[A-Z]{3}$/;
const PAID = new Set(['CAPTURED', 'SETTLED']);

async function readJson(req, limit = 10 * 1024) {
  let size = 0;
  const chunks = [];
  for await (const c of req) {
    size += c.length;
    if (size > limit) throw Object.assign(new Error('body too large'), { status: 413 });
    chunks.push(c);
  }
  try {
    const v = JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}');
    if (v && typeof v === 'object' && !Array.isArray(v)) return v;
  } catch (_) {}
  throw Object.assign(new Error('invalid json'), { status: 400 });
}

async function fetchStatus(transactionUtr) {
  const { token } = await issueSession();
  const url = `${BASE_URL}/checkout/apis/v2/transactions?${new URLSearchParams({ transactionUtr })}`;
  const r = await fetch(url, {
    headers: {
      Accept: 'application/json',
      Authorization: `Bearer ${token}`,
      'X-Username': USERNAME,
      'X-Trace-Id': `merchant-${Date.now()}`,
    },
  });
  const d = await r.json().catch(() => ({}));
  if (!r.ok) throw Object.assign(new Error(`Wio Pay status request failed (${r.status})`), { status: 502 });
  return d;
}

// Compares Wio Pay's own record with the order this server recorded.
function verifyAgainstOrder(order, txnUtr, s) {
  const problems = [];
  const status = String(s.responseStatus || '').toUpperCase();
  if (s.transactionUtr !== txnUtr) problems.push('transaction_mismatch');
  if (s.appUtr !== order.appUtr) problems.push('reference_mismatch');
  if (String(s.amount) !== String(order.amountMinor)) problems.push('amount_mismatch');
  if (String(s.currency || '').toUpperCase() !== order.currency) problems.push('currency_mismatch');
  if (!PAID.has(status)) problems.push('not_paid');
  return { verified: problems.length === 0, status, problems };
}

async function issueSession() {
  const r = await fetch(`${BASE_URL}/v1/apis/tokens`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Trace-Id': `merchant-${Date.now()}`,
      'X-Username': USERNAME,
    },
    body: JSON.stringify({ username: USERNAME, apiKey: API_KEY }),
  });
  const d = await r.json().catch(() => ({}));
  if (!r.ok || !d.token) {
    // Log status only — never the credentials or the token.
    throw new Error(`Wio Pay token request failed (${r.status})`);
  }
  return {
    token: d.token,
    username: USERNAME,
    expiresAt: new Date(Date.now() + TTL * 1000).toISOString(),
  };
}

http
  .createServer(async (req, res) => {
    // CORS for the Flutter web sample (mobile apps don't need it).
    // Echo the caller's origin only if it is on the allowlist.
    const origin = req.headers.origin;
    if (origin && ALLOWED_ORIGINS.has(origin)) {
      res.setHeader('Access-Control-Allow-Origin', origin);
    }
    res.setHeader('Access-Control-Allow-Methods', 'POST,OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type,Authorization,Accept');
    res.setHeader('Vary', 'Origin');
    if (req.method === 'OPTIONS') {
      res.writeHead(204);
      return res.end();
    }

    const send = (status, body) => {
      res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(body));
    };

    // Opening the server in a browser: explain it isn't the app.
    if (req.method === 'GET' && (req.url === '/' || req.url === '/health')) {
      return send(200, {
        status: 'ok',
        message: 'Merchant server is running. This is a backend for the app; open http://localhost:5050 to use the store.',
        endpoints: ['POST /wiopay/session', 'POST /orders', 'POST /wiopay/verify'],
      });
    }

    const routes = ['/wiopay/session', '/orders', '/wiopay/verify'];
    if (req.method !== 'POST' || !routes.includes(req.url)) {
      return send(404, { error: 'not_found' });
    }
    if (!isAuthorizedAppUser(req)) return send(401, { error: 'unauthorized' });

    try {
      if (req.url === '/wiopay/session') return send(200, await issueSession());

      const body = await readJson(req);

      // Record the order BEFORE checkout (demo: amount comes from the cart;
      // a real server prices the order itself).
      if (req.url === '/orders') {
        const { appUtr, amountMinor, currency } = body;
        if (!APP_UTR.test(appUtr || '') || !Number.isInteger(amountMinor) || amountMinor <= 0 || !CURRENCY.test(currency || '')) {
          return send(400, { error: 'invalid_order' });
        }
        if (orders.size >= MAX_ORDERS) orders.delete(orders.keys().next().value);
        orders.set(appUtr, { appUtr, amountMinor, currency, createdAt: Date.now() });
        return send(201, { appUtr });
      }

      // Verify AFTER the SDK returns: ask Wio Pay directly, compare with the
      // order recorded above. Only `verified: true` means "fulfil".
      const { appUtr, transactionUtr } = body;
      if (!APP_UTR.test(appUtr || '') || !TXN_UTR.test(transactionUtr || '')) {
        return send(400, { error: 'invalid_reference' });
      }
      const order = orders.get(appUtr);
      if (!order) return send(404, { error: 'order_not_found' });
      const result = verifyAgainstOrder(order, transactionUtr, await fetchStatus(transactionUtr));
      return send(200, { appUtr, transactionUtr, ...result });
    } catch (e) {
      console.error(e.message); // never the token, credentials or customer data
      if (e.status === 400 || e.status === 413) return send(e.status, { error: e.message.replace(/ /g, '_') });
      send(502, { error: req.url === '/wiopay/session' ? 'session_unavailable' : 'verification_unavailable' });
    }
  })
  .listen(PORT, HOST, () => {
    console.log(`Merchant server on http://${HOST}:${PORT}  (POST /wiopay/session → ${BASE_URL})`);
  });
