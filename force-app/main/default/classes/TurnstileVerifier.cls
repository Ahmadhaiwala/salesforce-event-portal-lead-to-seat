// Confirms a Cloudflare Turnstile token (the "I am human" check on the public registration form).
// The page can only produce a token after the visitor passes the check; the token is useless until
// Cloudflare confirms it here with the secret key, so calling the Apex endpoint directly (skipping
// the page) gets nowhere. Each token works once.
//
// Settings live in the Turnstile_Config__mdt record named Default (Setup, Custom Metadata Types,
// Manage Records). Enabled is off by default so a fresh deploy keeps working until the keys are in.
// API version is pinned to 62.0 like the other classes the guest user reaches.
public without sharing class TurnstileVerifier {

    public class Config {
        public Boolean enabled = false;
        public String siteKey;
        public String secret;
    }

    @TestVisible private static final String VERIFY_URL = 'https://challenges.cloudflare.com/turnstile/v0/siteverify';

    // Tests set this to try the check. Without it, tests run with the check off so they do not depend
    // on whatever the org has configured.
    @TestVisible private static Config testConfig;

    public static Config config() {
        if (testConfig != null) {
            return testConfig;
        }
        Config c = new Config();
        if (Test.isRunningTest()) {
            return c;
        }
        Turnstile_Config__mdt rec = Turnstile_Config__mdt.getInstance('Default');
        if (rec != null) {
            c.enabled = rec.Enabled__c == true;
            c.siteKey = rec.Site_Key__c;
            c.secret = rec.Secret_Key__c;
        }
        return c;
    }

    // ---------- visit pass ----------
    // The one check (when someone opens the site) earns a "visit pass": the expiry time plus an HMAC of it,
    // made with the secret key. It needs no storage, cannot be forged without the secret, and lets the event
    // list, bookings, interest-list requests and payments refuse anyone who skipped the check (a script calling
    // Apex directly). Nobody is asked to check again during the visit; when the pass runs out the page asks once more.
    @TestVisible private static final Integer VISIT_MINUTES = 60;

    public static String makeVisitPass() {
        Config c = config();
        if (!c.enabled || String.isBlank(c.secret)) {
            return 'open';
        }
        String expiry = String.valueOf(Datetime.now().addMinutes(VISIT_MINUTES).getTime());
        return expiry + '.' + sign(expiry, c.secret);
    }

    // True when the check is off, or the pass is genuine and not expired.
    public static Boolean isVisitPassValid(String pass) {
        Config c = config();
        if (!c.enabled) {
            return true;
        }
        if (String.isBlank(pass) || String.isBlank(c.secret) || !pass.contains('.')) {
            return false;
        }
        List<String> parts = pass.split('\\.');
        if (parts.size() != 2 || !parts[0].isNumeric()) {
            return false;
        }
        if (Long.valueOf(parts[0]) < Datetime.now().getTime()) {
            return false;
        }
        return sign(parts[0], c.secret) == parts[1];
    }

    private static String sign(String text, String secret) {
        Blob mac = Crypto.generateMac('HmacSHA256', Blob.valueOf(text), Blob.valueOf(secret));
        return EncodingUtil.convertToHex(mac);
    }

    // For a booking, an interest-list request or a payment: returns null when the visitor holds a genuine visit
    // pass (or the check is off), or the message to show them when not. No callout, so it can run any time.
    public static String checkVisit(String pass) {
        Config c = config();
        if (!c.enabled) {
            return null;
        }
        if (String.isBlank(c.secret)) {
            return 'The security check is turned on but not set up yet. Please contact the organiser.';
        }
        if (isVisitPassValid(pass)) {
            return null;
        }
        return 'Your security check has run out. Please complete the security check again.';
    }

    // Returns null when the visitor may go on, or the message to show them when not.
    // Used once per visit, when the site is opened (RegistrationHandler.startVisit).
    // Must run before any DML: Salesforce does not allow a callout after uncommitted changes.
    public static String check(String token) {
        Config c = config();
        if (!c.enabled) {
            return null;
        }
        if (String.isBlank(c.secret)) {
            return 'The security check is turned on but not set up yet. Please contact the organiser.';
        }
        if (String.isBlank(token)) {
            return 'Please complete the security check.';
        }
        HttpRequest req = new HttpRequest();
        req.setEndpoint(VERIFY_URL);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
        req.setBody('secret=' + EncodingUtil.urlEncode(c.secret, 'UTF-8')
            + '&response=' + EncodingUtil.urlEncode(token, 'UTF-8'));
        req.setTimeout(10000);
        try {
            HttpResponse res = new Http().send(req);
            if (res.getStatusCode() != 200) {
                return 'We could not confirm the security check. Please try again.';
            }
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            if (body.get('success') == true) {
                return null;
            }
            return 'The security check did not pass. Please try again.';
        } catch (Exception e) {
            // closed on purpose: if Cloudflare cannot be reached, nobody gets through unchecked
            return 'We could not confirm the security check. Please try again.';
        }
    }
}
