// Sends the portal's emails (booked, reminder, special request approved or rejected).
//
// Why: Salesforce sends from its own servers. With a gmail.com address as the visible From, Gmail sees mail
// that claims to be Gmail but did not come from Google, fails DMARC and bounces it. An Email Relay in
// Salesforce cannot fix this (it needs a domain you own). So when the Gmail relay is turned on, the mail is
// handed to a small Google Apps Script web app (scripts/gmail-relay) and Google itself sends it.
//
// The flows call this as an action ("Send Email (Gmail relay)"). It works in two ways:
//   - Relay on:  one Queueable per 50 emails posts them to the web app. It has to be a Queueable because a
//                record-triggered flow has already changed records, and Salesforce does not allow a callout
//                after uncommitted changes.
//   - Relay off: sends straight away with Messaging.sendEmail from the org-wide address, the way the flows
//                used to. This is also used when Enabled is ticked but the URL or secret is still empty.
//
// Settings live in the Mail_Relay_Config__mdt record named Default (Setup, Custom Metadata Types, Manage
// Records). Enabled is off by default so a fresh deploy keeps working until the relay is set up.
// A failed relay call throws, so the job shows as Failed in Setup, Apex Jobs.
public without sharing class EmailRelay implements Queueable, Database.AllowsCallouts {

    public class Config {
        public Boolean enabled = false;
        public String url;
        public String secret;
    }

    public class Message {
        public String toAddress;
        public String subject;
        public String body;
        public String htmlBody;
    }

    public class Request {
        @InvocableVariable(label='To address' required=true)
        public String toAddress;
        @InvocableVariable(label='Subject' required=true)
        public String subject;
        @InvocableVariable(label='Body' required=true)
        public String body;
        // Optional designed version of the same mail (see EmailTemplates). The plain body stays as the fallback.
        @InvocableVariable(label='HTML body' required=false)
        public String htmlBody;
    }

    public class EmailRelayException extends Exception {}

    // The verified org-wide address used when the relay is off.
    @TestVisible private static final String ORG_WIDE_ADDRESS = 'ahmadhaiwala3@gmail.com';
    // The Apps Script accepts at most 50 messages per call.
    @TestVisible private static final Integer CHUNK_SIZE = 50;

    // Tests set this to try the relay. Without it, tests run with the relay off so they do not depend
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
        Mail_Relay_Config__mdt rec = Mail_Relay_Config__mdt.getInstance('Default');
        if (rec != null) {
            c.enabled = rec.Enabled__c == true;
            c.url = rec.Web_App_URL__c;
            c.secret = rec.Shared_Secret__c;
        }
        return c;
    }

    private static Boolean relayReady(Config c) {
        return c.enabled && !String.isBlank(c.url) && !String.isBlank(c.secret);
    }

    // ---------- the flow action ----------
    @InvocableMethod(label='Send Email (Gmail relay)'
        description='Sends a plain text email. Goes through the Gmail relay when it is turned on, otherwise from the org-wide address.')
    public static void send(List<Request> requests) {
        List<Message> messages = new List<Message>();
        for (Request r : requests) {
            if (r == null || String.isBlank(r.toAddress)) {
                continue;
            }
            Message m = new Message();
            m.toAddress = r.toAddress.trim();
            m.subject = r.subject;
            m.body = r.body;
            m.htmlBody = r.htmlBody;
            messages.add(m);
        }
        if (messages.isEmpty()) {
            return;
        }
        if (!relayReady(config())) {
            sendDirect(messages);
            return;
        }
        for (Integer i = 0; i < messages.size(); i += CHUNK_SIZE) {
            List<Message> chunk = new List<Message>();
            for (Integer j = i; j < Math.min(i + CHUNK_SIZE, messages.size()); j++) {
                chunk.add(messages[j]);
            }
            System.enqueueJob(new EmailRelay(chunk));
        }
    }

    // ---------- relay off: the normal Salesforce way ----------
    private static void sendDirect(List<Message> messages) {
        Id orgWideId;
        List<OrgWideEmailAddress> owa = [SELECT Id FROM OrgWideEmailAddress WHERE Address = :ORG_WIDE_ADDRESS LIMIT 1];
        if (!owa.isEmpty()) {
            orgWideId = owa[0].Id;
        }
        List<Messaging.SingleEmailMessage> out = new List<Messaging.SingleEmailMessage>();
        for (Message m : messages) {
            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setToAddresses(new List<String>{ m.toAddress });
            mail.setSubject(m.subject);
            mail.setPlainTextBody(m.body);
            if (!String.isBlank(m.htmlBody)) {
                mail.setHtmlBody(m.htmlBody);
            }
            mail.setSaveAsActivity(false);
            if (orgWideId != null) {
                mail.setOrgWideEmailAddressId(orgWideId);
            }
            out.add(mail);
        }
        // false: one bad address must not stop the others (or the booking that triggered the flow)
        Messaging.sendEmail(out, false);
    }

    // ---------- relay on: the Queueable ----------
    private List<Message> messages;

    public EmailRelay(List<Message> messages) {
        this.messages = messages;
    }

    public void execute(QueueableContext ctx) {
        deliver(config(), messages);
    }

    // Posts the messages to the Apps Script web app and throws if it did not send them.
    @TestVisible
    private static void deliver(Config c, List<Message> messages) {
        List<Map<String, String>> items = new List<Map<String, String>>();
        for (Message m : messages) {
            items.add(new Map<String, String>{
                'to' => m.toAddress,
                'subject' => m.subject,
                'body' => m.body,
                'html' => m.htmlBody
            });
        }
        HttpRequest req = new HttpRequest();
        req.setEndpoint(c.url);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');
        req.setBody(JSON.serialize(new Map<String, Object>{ 'secret' => c.secret, 'messages' => items }));
        req.setTimeout(60000);
        HttpResponse res = new Http().send(req);

        // Apps Script answers a POST with a redirect; the result is at the address it points to. The mail
        // has already been handled by then, this is only to read whether it worked.
        Integer hops = 0;
        while (res.getStatusCode() >= 300 && res.getStatusCode() < 400
                && res.getHeader('Location') != null && hops < 3) {
            HttpRequest follow = new HttpRequest();
            follow.setEndpoint(res.getHeader('Location'));
            follow.setMethod('GET');
            follow.setTimeout(60000);
            res = new Http().send(follow);
            hops++;
        }

        if (res.getStatusCode() != 200) {
            throw new EmailRelayException('Gmail relay answered HTTP ' + res.getStatusCode()
                + '. Check the web app URL and that it is deployed for Anyone.');
        }
        Map<String, Object> result;
        try {
            result = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        } catch (Exception e) {
            // Google sends an HTML sign-in page when the deployment is not open to Anyone
            throw new EmailRelayException('Gmail relay did not answer with JSON. Check that the web app is deployed with access set to Anyone.');
        }
        if (result.get('ok') != true) {
            throw new EmailRelayException('Gmail relay did not send everything: ' + res.getBody());
        }
    }
}
