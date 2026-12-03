# Handover checklist: Torus BD dashboard

Live site: https://torusmind.vercel.app. Security, data access and deployment were tested on Dec 2, 2026. See `docs/SETUP.md` → "Security and go-live" for the details.

Only manual steps are left. Each one needs a login or a decision from Torus.

## Before handover (Kim)

- [ ] **Make the GitHub repo private:** GitHub → kimdudine/TorusMindDashboard → Settings → General → Danger Zone → Change visibility → Private. Vercel keeps deploying from it.
- [ ] **Supabase → Authentication → Sign In / Providers:** turn off "Allow new users to sign up" and anonymous sign-ins. The database already blocks strangers; this is a second lock.
- [ ] **Supabase → Authentication → Attack Protection:** turn on leaked-password protection (Pro plan).
- [ ] **Starting passwords:** give Shari (docshari@), Annette (abennett@) and info@ their passwords directly. Each signs in once at the live site and logs a test touch on a partner.
  - Supabase's built-in email only reaches people on your Supabase team, so "Forgot password" and "Email me a sign-in link" won't reach torusmedicine.com addresses until custom email (SMTP) is set up under Authentication → Emails → SMTP.

## Decisions for Torus

- [ ] **Hosting:** Vercel Pro ($20/month; Hobby doesn't allow commercial use) or Cloudflare Pages (free; setup steps are in `docs/SETUP.md`).
- [ ] **Package prices:** confirm the real prices. Until then, revenue and ROI figures use placeholders.
- [ ] **Opening date:** Settings in the dashboard currently says Sep 9, 2026; the tracker sheet says Jan 5, 2027. Pick one and save it in Settings.

## Go-live on the client's domain (Kim + Jen)

1. Add `bd.torusmedicine.com` in Vercel (or Cloudflare) → Domains. Jen adds the CNAME record it shows in DNS.
2. Supabase → Authentication → URL Configuration:
   - Site URL = `https://bd.torusmedicine.com`
   - Redirect URLs: add `https://bd.torusmedicine.com/**`
3. Webflow: add a "Team login" link or button to `https://bd.torusmedicine.com`. Embedding is already allowed from torusmedicine.com.

No code changes are needed for any of these.
