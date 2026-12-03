# Setup: GitHub → Vercel now, Supabase later

The dashboard is a static site in `dashboard/`. There are no dependencies.

- **Without a database:** it runs in **demo mode** with fictional sample data. Edits last until the page closes.
- **With Supabase settings in Vercel:** it switches to **live mode**, with team login, saved data and live updates. Nothing in the code changes.

## Part 1: Deploy to Vercel (now)

1. Sign in at vercel.com with GitHub. Click **Add New → Project** and import `kimdudine/TorusMindDashboard`.
2. Leave every setting as it is. `vercel.json` already sets:
   - the build (`node scripts/write-config.mjs`)
   - the output folder (`dashboard`)
   - security headers, including `noindex` so search engines skip it
3. Click **Deploy**. You get a URL like `torus-mind-dashboard.vercel.app` in demo mode.
4. From now on, every push to `main` redeploys automatically, and every branch gets its own preview link.

Optional: add a custom domain such as `bd.torusmedicine.com` under Project → Settings → Domains.

## Part 2: Connect Supabase (when the client's account is ready)

**Patient privacy:** this database never stores patient details.
- Patient leads are saved as **monthly counts** only.
- IntakeQ exports are summarized in the browser before anything is sent.
- So no HIPAA business associate agreement is needed, and the Free or Pro plan is enough.
- Don't add columns or tables that store patient names, IntakeQ IDs, dates of birth or health details. Patient-level data would need Supabase's Team plan, its HIPAA add-on and a signed BAA.

1. **Create the project.** At supabase.com, create a project (region: East US). Save the database password somewhere safe.
2. **Create the tables.** In SQL Editor, paste and run `supabase/schema.sql`. It creates:
   - the tables
   - team-only security rules
   - live updates
   - the import function
3. **Add yourself as the first admin.** In SQL Editor, run this with your email (lowercase):
   ```sql
   insert into public.team_members (email, name, role) values ('kim@torusmedicine.com', 'Kim', 'admin');
   ```
4. **Load the playbook's partner targets (optional).** Run `supabase/seed_playbook_partners.sql`.
5. **Set up sign-in.** Go to Authentication → URL Configuration:
   - **Site URL:** your Vercel URL
   - **Redirect URLs:** add the Vercel URL. Add `https://*-kimdudine.vercel.app/**` too if you want preview links to work.
   - Email sign-in (magic link) is on by default. Only emails on the team list can see data; anyone else who signs in sees a "not on the team list" message.
6. **Copy the keys.** Under Project Settings → API, copy the **Project URL** and the **anon public** key. Never use the `service_role` key here.
7. **Add the keys to Vercel.** Under Project → Settings → Environment Variables, add:
   - `SUPABASE_URL` = the Project URL
   - `SUPABASE_ANON_KEY` = the anon key
8. **Redeploy.** Go to Vercel → Deployments → Redeploy. Settings → Data connection should now show **Live**.
9. **Add the rest of the team.** In the dashboard, open Settings → Team and add each person's email, then create their account in Supabase (see "Adding someone later" below).

## Live setup as of Nov 28, 2026 (already done)

- **Supabase project:** `syiodrglduspjdoiwafe` (East US). `schema.sql` and the event-schedule migration are applied, the 13 playbook partners and the Nov 17 IntakeQ monthly counts are loaded, and the opening date is Sep 9, 2026.
- **Vercel:** no env vars needed. `scripts/write-config.mjs` falls back to this project's URL and **publishable** key (public by design; row-level security protects the data). Set `SUPABASE_URL` / `SUPABASE_ANON_KEY` per environment to point at another project. The build stops if the key is a secret/service_role key, and production never deploys in demo mode. `TORUS_DEMO_MODE=1` works for previews only.
- **Team accounts:** created and email-confirmed for kim.dudine@gmail.com and docshari@ (admins), info@ and abennett@torusmedicine.com (members).

### Passwords

Each account starts without a password. Set one of these two ways:

1. **Supabase SQL Editor (quickest, no email needed).** Replace the password and run it once per person:
   ```sql
   update auth.users
      set encrypted_password = crypt('CHOOSE-A-PASSWORD', gen_salt('bf')), updated_at = now()
    where email = 'docshari@torusmedicine.com';
   ```
   Or, in Authentication → Users, open the user's ⋯ menu and send a password recovery email.
2. **From the sign-in screen.** Click "Forgot or need to set your password?". This needs working email: the Supabase built-in mailer only delivers to the Supabase org's own members, so set up custom SMTP (Authentication → Emails → SMTP settings) before relying on it for @torusmedicine.com.

### Sign-in URLs

In Authentication → URL Configuration, set **Site URL** to the Vercel URL and add `https://YOUR-VERCEL-URL/**` under Redirect URLs. Password sign-in works without this; email links and password-reset links need it.

### Adding someone later

**Order matters:** sign-up is closed in the database, so an account can only be created for an email that is already on the team list.

1. Add their email in Settings → Team (admins only).
2. Then create their account in Supabase (Authentication → Users → Add user → Create new user, with "Auto confirm" ticked).

If step 2 says "Database error saving new user", the email isn't on the team list yet. To remove someone, delete their user in Authentication → Users and remove them from the team list. The database always keeps at least one admin.

## Weekly routine (live mode)

1. In IntakeQ, export the new clients or form submissions as CSV. Include the "How did you hear about us?" field, plus the referring provider, consult date and package if you have them.
2. In the dashboard, go to **Patients → Import IntakeQ export** and choose the file.
3. Match the columns and pick "Came in via". For the discovery form export, pick "Discovery form (website)".
4. Preview the totals, then save. Re-importing a month replaces that month's counts for that channel, so nothing double-counts.
5. Partner touches, events and stage moves are entered as they happen, and every open screen updates live.

## Local preview

```bash
npm run dev                                         # http://localhost:4173 (demo mode; writes dashboard/config.js, which is never committed)
npm run check                                       # secret scan (also runs on every Vercel build)
python3 scripts/shoot.py && python3 scripts/func.py # screenshots + click-through checks
```


## Optional V6 event schedule fields

For live event start time, end time and logistics notes, a Torus Supabase administrator must execute `supabase/migrations/20261117_event_schedule.sql` against the correct instance after review. This adds three nullable/backward-compatible event columns. V6 feature-detects them and hides those inputs on older schemas, preserving existing data and event functionality. The dashboard does not run migrations from the browser. These fields do **not** establish a Google Calendar or Google Sheets connection.


## Security and go-live (Nov 29, 2026)

**Status (Dec 2, 2026):** everything below is live, including the database sign-up block. Tested on the live database (all test writes rolled back):
- All four team members can read and edit all partners, counts and settings.
- Only admins can change the team list, and the last admin can't be removed.
- A signed-in stranger sees nothing, and anonymous visitors are refused.
- An email that isn't on the team list can't create an account.
- Oversized text, malformed IDs and bad imports are rejected.

The production site (https://torusmind.vercel.app) was also checked in a real signed-in browser: it serves every security header, loads the live data with no console errors, and saves changes.

### What is enforced

- **Data access:** every table has row-level security. Only signed-in users whose **confirmed** email is on `team_members` can read or write. Visitors who aren't signed in get nothing. Only admins change the team list, and the last admin can't be removed or demoted. The team checks live in a `private` schema that the API doesn't expose. See `supabase/migrations/20261129_security_hardening.sql`.
- **Sign-up:** closed in the database. A trigger on `auth.users` rejects any new account whose email isn't on the team list.
- **Input:** the database rejects malformed IDs, unknown activities, oversized text and out-of-range numbers. The forms trim input and cap field lengths to match. All queries go through supabase-js (parameterized), and all user text is HTML-escaped before display.
- **API responses:** each query names its columns (no `select *`).
- **Sessions:** the Supabase session (PKCE flow) is kept in the browser and refreshed automatically. It signs out after 8 hours without use, and on Sign out.
- **Login:**
  - Supabase rate-limits sign-in on the server.
  - The browser adds a growing lockout after 5 failed passwords.
  - Emailed links are limited to one a minute.
- **Headers (`vercel.json`):**
  - a strict CSP (no inline scripts, Supabase plus the pinned supabase-js from jsDelivr only)
  - HSTS (Vercel also redirects HTTP to HTTPS)
  - `nosniff`, a referrer policy and a permissions policy
  - cross-origin opener and resource policies
  - `noindex`
  - `no-store` on `index.html` and `config.js`
- **Secrets:** only the publishable key reaches the browser. `scripts/check-secrets.mjs` fails the build if a secret key or token appears in the repo or the served files. A scan of all Git history on all four branches (Nov 29, 2026) found no secret keys; the only key ever committed is the publishable key, so nothing needed rotating. **If a secret or service_role key is ever exposed:** rotate it in Supabase → Project Settings → API Keys, then update Vercel env vars and redeploy.
- **No server code:** the site is static (no Vercel API routes). Every data request is authorized by Supabase on the server with the user's token and row-level security.

### Connecting the client's domain and Webflow site

1. **Vercel → Project → Settings → Domains:** add `bd.torusmedicine.com`. Jen adds the CNAME record Vercel shows in Webflow/DNS. Set the `.vercel.app` domain to redirect to it.
2. **Supabase → Authentication → URL Configuration:**
   - **Site URL:** `https://bd.torusmedicine.com`
   - **Redirect URLs:** `https://bd.torusmedicine.com/**`, and keep the `.vercel.app` URL until the domain works.
3. **Webflow:** link to `https://bd.torusmedicine.com` (for example a "Team login" button). Embedding in an iframe is already allowed from `torusmedicine.com` and `www.torusmedicine.com` (`frame-ancestors` in `vercel.json`). To allow another site, such as a `*.webflow.io` staging domain, add it to that same line.
4. **CORS:** the dashboard serves no API, and its files only answer cross-origin reads from `https://bd.torusmedicine.com` (the `Access-Control-Allow-Origin` line in `vercel.json`). If the domain changes, change that one value.

### Hosting on Cloudflare Pages instead of Vercel (optional)

Vercel's free Hobby plan is for non-commercial use, so production needs Vercel Pro or another host. To use Cloudflare Pages (free, commercial use allowed):

1. Cloudflare → Workers & Pages → Create → Pages → connect the GitHub repo.
2. Use these build settings:
   - **Production branch:** `main`
   - **Build command:** `node scripts/write-config.mjs && node scripts/check-secrets.mjs`
   - **Output directory:** `dashboard`
   - **Environment variable:** `NODE_VERSION` = `22`
3. The build writes `dashboard/_headers` from `vercel.json`, so Cloudflare sends the same security headers. Production never deploys in demo mode.
4. Add `bd.torusmedicine.com` under Custom domains, then do step 2 of "Connecting the client's domain" above with that URL.

### Supabase dashboard settings to confirm (not reachable from code)

These live in Authentication settings:

- **Sign In / Providers:** turn off "Allow new users to sign up" (belt and braces; the database already blocks it) and anonymous sign-ins.
- **Attack Protection:** turn on leaked-password protection (Pro plan) and a CAPTCHA if you want bot protection on the sign-in form.
- **Rate Limits:** keep the defaults or lower them.

The project has no storage buckets. If one is added later, keep it private.
