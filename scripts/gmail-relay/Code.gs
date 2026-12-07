// Gmail relay for the event portal.
//
// Why this exists: Salesforce sends mail from its own servers. When the visible From address is a
// gmail.com address, Gmail sees mail that claims to be from gmail.com but did not come from Google,
// fails DMARC, and bounces it. An Email Relay in Salesforce cannot fix that (it needs a domain you own).
// This script makes Google itself send the mail, so it always passes Gmail's checks.
//
// Salesforce (the EmailRelay Apex class) POSTs a JSON body here; this script sends each message from the
// Google account that deployed it. See README.md in this folder for the setup steps.
//
// Request:  { "secret": "...", "messages": [ { "to": "a@b.com", "subject": "...", "body": "...", "html": "..." } ] }  (html is optional)
// Response: { "ok": true, "sent": 2, "failed": [] }   (or { "ok": false, "error": "..." })

var SENDER_NAME = 'Event Team';
var MAX_MESSAGES_PER_CALL = 50;

function doPost(e) {
  try {
    var req = JSON.parse(e.postData.contents);

    var secret = PropertiesService.getScriptProperties().getProperty('RELAY_SECRET');
    if (!secret || !sameText_(String(req.secret || ''), secret)) {
      return reply_({ ok: false, error: 'unauthorized' });
    }

    var messages = req.messages || [];
    if (messages.length === 0) {
      return reply_({ ok: true, sent: 0, failed: [] });
    }
    if (messages.length > MAX_MESSAGES_PER_CALL) {
      return reply_({ ok: false, error: 'too many messages in one call (max ' + MAX_MESSAGES_PER_CALL + ')' });
    }
    // A free Gmail account can send about 100 recipients a day; a Workspace account about 1500.
    if (MailApp.getRemainingDailyQuota() < messages.length) {
      return reply_({ ok: false, error: 'daily Gmail sending quota used up' });
    }

    var sent = 0;
    var failed = [];
    messages.forEach(function (m) {
      try {
        if (!m.to || !/^[^@\s,;]+@[^@\s,;]+\.[^@\s,;]+$/.test(m.to)) {
          throw new Error('bad address');
        }
        var options = {
          to: m.to,
          subject: String(m.subject || '').substring(0, 250),
          body: String(m.body || ''),
          name: SENDER_NAME
        };
        // the designed version; the plain body above stays as the fallback for mail apps that do not show HTML
        if (m.html) {
          options.htmlBody = String(m.html);
        }
        MailApp.sendEmail(options);
        sent++;
      } catch (err) {
        failed.push({ to: m.to, error: String(err) });
      }
    });
    return reply_({ ok: failed.length === 0, sent: sent, failed: failed });
  } catch (err) {
    return reply_({ ok: false, error: String(err) });
  }
}

// Opening the web app URL in a browser shows this, so you can tell the deployment is live.
function doGet() {
  return reply_({ ok: true, service: 'gmail-relay', quotaLeft: MailApp.getRemainingDailyQuota() });
}

function reply_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}

// Compares without stopping at the first different character.
function sameText_(a, b) {
  if (a.length !== b.length) {
    return false;
  }
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

// Run this once by hand from the editor (Run > authorizeOnce). It makes Google ask for the permission
// to send mail, which the web app cannot ask for by itself.
function authorizeOnce() {
  Logger.log('Quota left today: ' + MailApp.getRemainingDailyQuota());
}
