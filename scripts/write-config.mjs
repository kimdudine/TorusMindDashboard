// Runs at deploy time on Vercel (vercel.json buildCommand) or Cloudflare Pages (same build command).
// Writes dashboard/config.js from env vars; on Cloudflare Pages it also writes dashboard/_headers from vercel.json,
// so both hosts send the same security headers.
//
// Keys: the browser only ever gets the Supabase project URL and the PUBLISHABLE (anon) key. That key is
// public by design; row-level security (supabase/schema.sql + migrations) is what protects the data.
// The build refuses to ship a secret / service_role key, and refuses to deploy production without a
// live database (it never falls back to demo mode in production).
//
// Environment variables (set per environment in Vercel → Settings → Environment Variables):
//   SUPABASE_URL        https://<project-ref>.supabase.co
//   SUPABASE_ANON_KEY   the publishable key (sb_publishable_…) or legacy anon JWT. NEVER the secret/service_role key.
//   TORUS_DEMO_MODE=1   preview/local only: fictional sample data, no database.
import { writeFileSync, existsSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

// Torus's project. Both values are public (they are sent to every browser); Vercel env vars override them.
const DEFAULT_URL = 'https://syiodrglduspjdoiwafe.supabase.co';
const DEFAULT_KEY = 'sb_publishable_K-iILkvafuvFFpxymJFU_g_WFoFeqDO';

const onCloudflare = !!process.env.CF_PAGES;
const onVercel = !!process.env.VERCEL || onCloudflare; // any deployed build
const env = process.env.VERCEL_ENV
  || (onCloudflare ? ((process.env.CF_PAGES_BRANCH || '') === (process.env.TORUS_PRODUCTION_BRANCH || 'main') ? 'production' : 'preview') : '')
  || (process.env.VERCEL ? 'preview' : 'local'); // production | preview | development | local
const forceDemo = process.env.TORUS_DEMO_MODE === '1';
const fail = (msg) => { console.error(`[torus] BUILD STOPPED: ${msg}`); process.exit(1); };

const url = forceDemo ? '' : (process.env.SUPABASE_URL || DEFAULT_URL).trim().replace(/\/+$/, '');
const key = forceDemo ? '' : (process.env.SUPABASE_ANON_KEY || DEFAULT_KEY).trim();

// 1. Never ship a secret key to the browser.
const jwtRole = (k) => { try { return JSON.parse(Buffer.from(k.split('.')[1], 'base64url').toString()).role; } catch { return ''; } };
if (/^sb_secret_/i.test(key) || /service_role/i.test(key) || (key.split('.').length === 3 && jwtRole(key) !== 'anon')) {
  fail('SUPABASE_ANON_KEY is a secret (service_role) key. Use the publishable/anon key, and rotate the secret key in Supabase now.');
}

const live = /^https:\/\/[a-z0-9-]+\.supabase\.co$/.test(url) && key.length > 20;
if ((url || key) && !live) console.warn('[torus] SUPABASE_URL or SUPABASE_ANON_KEY looks wrong.');

// 2. Production always runs against the real database, behind sign-in.
if (env === 'production' && !live) fail('production needs SUPABASE_URL and SUPABASE_ANON_KEY (and no TORUS_DEMO_MODE). The previous deployment stays live.');

// 3. Demo data. demo/torus-demo.json holds Torus's real counts and partner list, so it is only ever used
//    locally, never in a deployed build. Deployed demo mode (previews) uses the fictional sample in sample.js.
let demoCfg = null;
if (!live) {
  const demoJsonPath = fileURLToPath(new URL('../demo/torus-demo.json', import.meta.url));
  const demoCsv = (process.env.DEMO_CSV ?? 'sample-upload.csv').trim();
  if (!onVercel && existsSync(demoJsonPath)) demoCfg = JSON.parse(readFileSync(demoJsonPath, 'utf8'));
  else if (demoCsv && /^[\w.-]+\.csv$/.test(demoCsv)) demoCfg = { csv: demoCsv };
}

const cfg = live ? JSON.stringify({ supabaseUrl: url, supabaseAnonKey: key }) : 'null';
const out = fileURLToPath(new URL('../dashboard/config.js', import.meta.url));
writeFileSync(out, `/* Generated at build time (${env}). ${live ? 'LIVE: Supabase connected.' : 'DEMO: sample data.'} Do not commit. */\nwindow.TORUS_CONFIG = ${cfg};\n${!live && demoCfg ? `window.TORUS_DEMO = ${JSON.stringify(demoCfg)};\n` : ''}`);
console.log(`[torus] config.js written for ${env}: ${live ? 'live (' + url + ')' : 'demo mode'}`);

// Cloudflare Pages reads headers from a _headers file in the output folder. Build it from vercel.json (one source of truth).
if (onCloudflare) {
  const vercel = JSON.parse(readFileSync(fileURLToPath(new URL('../vercel.json', import.meta.url)), 'utf8'));
  const toPath = (src) => (src === '/(.*)' ? '/*' : src);
  const body = vercel.headers.map((h) => `${toPath(h.source)}\n${h.headers.map((x) => `  ${x.key}: ${x.value}`).join('\n')}`).join('\n\n') + '\n';
  writeFileSync(fileURLToPath(new URL('../dashboard/_headers', import.meta.url)), body);
  console.log('[torus] _headers written for Cloudflare Pages');
}
