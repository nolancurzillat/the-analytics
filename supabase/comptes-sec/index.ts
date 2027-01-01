// The Analytics : relais vers les comptes officiels publiés à la SEC (data.sec.gov).
// Fonction Supabase « comptes-sec ». Installation : voir LISEZ-MOI-comptes-sec.md. Aucun secret dans ce fichier.
// Le site de la SEC ne répond pas directement à une page web, d'où ce relais. Il ne garde rien et ne transmet rien sur l'utilisateur :
// il vérifie que la demande vient d'un compte connecté, va chercher les comptes de l'entreprise, et ne renvoie que les lignes demandées.
const AGENT = { 'User-Agent': 'The Analytics the.analytics.app@gmail.com' };   // identification exigée par la SEC
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const answer = (status, body) => new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
let tickers = null, tickersAt = 0;
const calls = new Map();   // demandes récentes par compte, pour éviter les abus

async function cikOf(ticker) {
  if (!tickers || Date.now() - tickersAt > 24 * 3600e3) {
    const r = await fetch('https://www.sec.gov/files/company_tickers.json', { headers: AGENT });
    if (!r.ok) throw new Error('sec ' + r.status);
    const m = new Map();
    for (const x of Object.values(await r.json())) if (!m.has(x.ticker)) m.set(x.ticker, x.cik_str);
    tickers = m; tickersAt = Date.now();
  }
  return tickers.get(ticker);
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return answer(405, { error: 'method' });
  try {
    const auth = req.headers.get('authorization') || '', apikey = req.headers.get('apikey') || '';
    const who = await fetch(Deno.env.get('SUPABASE_URL') + '/auth/v1/user', { headers: { authorization: auth, apikey } });
    if (!who.ok) return answer(401, { error: 'login' });
    const id = (await who.json()).id, now = Date.now();
    const recent = (calls.get(id) || []).filter((t) => now - t < 60e3);
    if (recent.length >= 20) return answer(429, { error: 'rate' });
    calls.set(id, [...recent, now]);

    const q = await req.json().catch(() => ({}));
    const ticker = String(q.ticker || '').toUpperCase().replace('.', '-');
    const tags = (Array.isArray(q.tags) ? q.tags : []).slice(0, 150).filter((t) => /^(i:)?[A-Za-z]{3,160}$/.test(t));
    if (!/^[A-Z0-9-]{1,10}$/.test(ticker) || !tags.length) return answer(400, { error: 'request' });

    const cik = await cikOf(ticker);
    if (!cik) return answer(200, { found: false });
    const r = await fetch('https://data.sec.gov/api/xbrl/companyfacts/CIK' + String(cik).padStart(10, '0') + '.json', { headers: AGENT });
    if (r.status === 404) return answer(200, { found: false });
    if (!r.ok) return answer(502, { error: 'sec ' + r.status });
    const J = await r.json(), since = (new Date().getFullYear() - 7) + '-01-01', facts = { 'us-gaap': {}, 'ifrs-full': {} };
    for (const t of tags) {
      const set = t.startsWith('i:') ? 'ifrs-full' : 'us-gaap', name = t.replace('i:', ''), k = ((J.facts || {})[set] || {})[name];
      if (!k) continue;
      const units = {};
      for (const u of Object.keys(k.units)) units[u] = k.units[u].filter((x) => x.end >= since).map((x) => ({ start: x.start, end: x.end, val: x.val, form: x.form, filed: x.filed }));
      facts[set][name] = { units };
    }
    return answer(200, { found: true, name: J.entityName, facts });
  } catch (e) {
    console.error(e);
    return answer(500, { error: 'server' });
  }
});