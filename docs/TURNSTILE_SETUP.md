# Turnstile security check (CAPTCHA)

The registration form can show a Cloudflare Turnstile check ("I am human") before a booking or an
interest-list sign-up is sent. It is **off until you switch it on**, so a deploy never breaks the site.

## How it works

1. `turnstileCheck` (LWC) shows the `TurnstileFrame` static resource in an iframe. That small page draws the
   Cloudflare widget (Cloudflare's script cannot run inside a Lightning component on an Experience site) and
   posts the one-time token back to the wizard.
2. The wizard sends the token with `registerCandidate`. Booking and interest-list buttons stay disabled until
   the visitor passes.
3. `RegistrationHandler.registerCandidate` calls `TurnstileVerifier.check` **first**, before anything is saved.
   It confirms the token with Cloudflare using the secret key. No valid token, no booking, so calling the
   Apex method directly does not get around the check. It fails closed: if Cloudflare cannot be reached,
   the visitor is asked to try again.
4. A token works once, so the widget is reset after every attempt.

## First-visit check (scraping protection)

When the check is on, a visitor sees "One quick check" before any event is shown. Passing it trades the
one-time token for a **visit pass** (`RegistrationHandler.startVisit`): an expiry time signed with the secret key
(HMAC), valid for 60 minutes and kept in the browser's session storage. `EventController.getOpenEvents` refuses
anyone without a valid pass, so a script that calls the Apex method directly gets an error instead of the list.
Bookings and interest-list sign-ups still need their own fresh check each time.
If the pass expires, the gate comes back. This slows down bots and scrapers; it does not make the event list
secret from a determined person who passes the check.

## Turn it on

1. Cloudflare dashboard, Turnstile, create a widget. Add the site's hostname (the `*.my.site.com` host)
   to its hostnames. Copy the Site key and Secret key.
2. Deploy this project (adds the config type, remote site, trusted site, static resource, component).
3. In the org: Setup, Custom Metadata Types, **Turnstile Config**, Manage Records, edit **Default**:
   paste the Site key and the Secret key, tick **Enabled**, save.
   The secret lives only in the org. Never put it in the repo or in chat.
4. If the widget does not draw on the site, open the browser console. A message about a blocked script or
   frame from `challenges.cloudflare.com` means the site's trusted sites need it too: Experience Builder,
   Settings, Security, add `https://challenges.cloudflare.com` (the deployed CSP Trusted Site covers frames and
   connections; scripts can be a per-site setting).
5. Publish the site, open it in a private window, and book. Also try the interest-list popup on a full event.

To switch the check off, untick **Enabled** on the same record.

## Rotating the secret

Cloudflare, Turnstile, the widget, rotate the secret key. Paste the new one into the Default record.
