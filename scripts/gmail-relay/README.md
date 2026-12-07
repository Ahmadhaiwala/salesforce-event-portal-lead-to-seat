# Gmail relay

Salesforce sends mail from its own servers. When the visible From address is a `gmail.com` address,
Gmail sees mail that claims to be Gmail but did not come from Google, fails DMARC and **bounces it**.
Salesforce's Email Relay cannot fix this, because a relay needs a domain you own, and `gmail.com` can't be
added.

This relay makes Google send the mail instead. Salesforce (`EmailRelay.cls`) posts each email to a small
Apps Script web app, and the script sends it from your Gmail account, so Gmail accepts it.

Limits: a free Gmail account can send about **100 emails a day** (Google Workspace about 1,500). That is
enough for a demo. For real volume, move to your own domain with SPF, DKIM and DMARC.

## Set it up (about 10 minutes)

1. Go to <https://script.google.com> signed in as **ahmadhaiwala3@gmail.com**, then **New project**. Name it
   `Event Portal Gmail Relay`.
2. Replace the contents of `Code.gs` with [`Code.gs`](Code.gs) from this folder.
3. Add the secret: **Project Settings** (gear icon) > **Script Properties** > **Add script property**.
   Name `RELAY_SECRET`, value a long random text (for example 40 random letters and digits). Keep a copy.
4. Give Google permission to send mail: in the editor pick the function `authorizeOnce`, click **Run**,
   then **Review permissions** and allow. (If Google warns the app is unverified, choose Advanced > Go to
   project. It is your own script.)
5. **Deploy** > **New deployment** > type **Web app**:
   - Execute as: **Me**
   - Who has access: **Anyone**
   - **Deploy**, then copy the **Web app URL** (ends in `/exec`).
   Anyone can reach the URL, but without the secret it does nothing.
6. Check it is live: open the URL in a browser. You should see `{"ok":true,"service":"gmail-relay",...}`.
7. Deploy the Salesforce side (`sf project deploy start`), then in the org:
   **Setup > Custom Metadata Types > Mail Relay Config > Manage Records > Default > Edit**
   - Enabled: ticked
   - Web App URL: the URL from step 5
   - Shared Secret: the same text as `RELAY_SECRET`
8. Book a test event with a Gmail address as the attendee. The email arrives from "Event Team"
   (ahmadhaiwala3@gmail.com).

Never commit the secret or the URL to the repo. They live only in the org and in Script Properties.

## If something fails

Setup > **Apex Jobs**: a failed `EmailRelay` job shows the reason.

| Message | Meaning |
|---|---|
| `answered HTTP 4xx/5xx` | Wrong Web App URL, or the deployment was removed. |
| `did not answer with JSON` | The deployment's access is not **Anyone** (Google sent a sign-in page). Redeploy. |
| `did not send everything ... unauthorized` | Shared Secret in the org differs from `RELAY_SECRET`. |
| `... daily Gmail sending quota used up` | Over 100 emails today. Wait for the quota to reset. |

If you change `Code.gs` later, use **Deploy > Manage deployments > Edit > New version**. The URL stays the same.

The designed (HTML) emails need the current `Code.gs`: it passes each mail's `html` to Gmail. If you set the relay up
before that change, paste the new `Code.gs` and publish a New version, otherwise the mails arrive as plain text.

To go back to the normal Salesforce sending, clear **Enabled** on the Mail Relay Config record.
