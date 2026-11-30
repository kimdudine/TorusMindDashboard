// Fails the build if anything secret-looking is about to be served, or is tracked in the repo.
// Runs on every Vercel build (see vercel.json) and with `npm run check`.
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execSync } from 'node:child_process';

const root = fileURLToPath(new URL('..', import.meta.url));
const TEXT = /\.(js|mjs|cjs|html|css|json|csv|svg|md|sql|py|txt|yml|yaml|toml|env)$|^\.env/i;
const RULES = [
  [/sb_secret_[A-Za-z0-9_-]{10,}/, 'Supabase secret key'],
  [/eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/, 'JWT (check it is not a service_role key)'],
  [/-----BEGIN [A-Z ]*PRIVATE KEY-----/, 'private key'],
  [/\b(sk|rk)_live_[A-Za-z0-9]{10,}/, 'Stripe live key'],
  [/\bAKIA[0-9A-Z]{16}\b/, 'AWS access key'],
  [/\bgh[pousr]_[A-Za-z0-9]{30,}/, 'GitHub token'],
  [/\bxox[abprs]-[A-Za-z0-9-]{10,}/, 'Slack token'],
  [/\bAIza[0-9A-Za-z_-]{35}\b/, 'Google API key'],
  [/postgres(?:ql)?:\/\/[^\s'"]+:[^\s'"@]+@/, 'database URL with a password'],
];
const jwtRole = (t) => { try { return JSON.parse(Buffer.from(t.split('.')[1], 'base64url').toString()).role; } catch { return '?'; } };

let files;
try { files = execSync('git ls-files', { cwd: root, encoding: 'utf8' }).split('\n').filter(Boolean); }
catch { files = []; }
const walk = (d) => readdirSync(d).flatMap((n) => { const p = join(d, n); return statSync(p).isDirectory() ? walk(p) : [relative(root, p)]; });
files = [...new Set([...files, ...walk(join(root, 'dashboard'))])];

const hits = [];
for (const f of files) {
  if (!TEXT.test(f) || f.startsWith('scripts/check-secrets')) continue;
  let s; try { s = readFileSync(join(root, f), 'utf8'); } catch { continue; }
  for (const [re, what] of RULES) {
    const m = s.match(re); if (!m) continue;
    if (what.startsWith('JWT') && jwtRole(m[0]) === 'anon') continue; // legacy anon keys are public by design
    hits.push(`${f}: ${what}`);
  }
  if (/^\.env/.test(f.split('/').pop()) && !f.endsWith('.example')) hits.push(`${f}: .env file must not be committed or served`);
}
if (hits.length) { console.error('[torus] Possible secrets found:\n  ' + hits.join('\n  ')); process.exit(1); }
console.log(`[torus] secret scan clean (${files.length} files)`);
