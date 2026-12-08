// Talks to the Razorpay REST API (Payment Links, status, refunds) and checks webhook signatures.
//
// Calls go to https://api.razorpay.com (allowed by the Remote Site Setting "Razorpay_API") with the Key ID and
// Key Secret from the Razorpay_Config__mdt record, entered in Setup and never kept in the repo. Amounts are in paise (rupees x 100), as Razorpay expects.
// This class never touches the database, so it can be called before any DML in a transaction
// (Salesforce does not allow a callout after a save).
// API version is pinned to 62.0 like the other classes the guest user reaches.
public without sharing class RazorpayClient {

    public class RazorpayException extends Exception {}

    // What we need from a Razorpay payment link.
    public class PaymentLink {
        public String id;
        public String shortUrl;
        // created, partially_paid, paid, expired or cancelled
        public String status;
        // the captured payment, once paid
        public String paymentId;
    }

    @TestVisible private static final String BASE = 'https://api.razorpay.com/v1';
    @TestVisible private static final Integer TIMEOUT_MS = 20000;

    // A payment link the visitor opens to pay. reference is our own unique id (Payment__c.Reference__c).
    // The link stops working after expiresInMinutes (Razorpay needs at least 15).
    public static PaymentLink createPaymentLink(Long amountPaise, String reference, String description,
                                                String customerName, String customerEmail,
                                                String callbackUrl, Integer expiresInMinutes) {
        Map<String, Object> body = new Map<String, Object>{
            'amount' => amountPaise,
            'currency' => 'INR',
            'accept_partial' => false,
            'reference_id' => reference,
            'description' => description,
            'reminder_enable' => false,
            'notify' => new Map<String, Object>{ 'sms' => false, 'email' => false },
            'expire_by' => (Datetime.now().addMinutes(Math.max(expiresInMinutes == null ? 30 : expiresInMinutes, 16)).getTime() / 1000)
        };
        Map<String, Object> customer = new Map<String, Object>();
        if (String.isNotBlank(customerName)) { customer.put('name', customerName); }
        if (String.isNotBlank(customerEmail)) { customer.put('email', customerEmail); }
        if (!customer.isEmpty()) { body.put('customer', customer); }
        if (String.isNotBlank(callbackUrl)) {
            body.put('callback_url', callbackUrl);
            body.put('callback_method', 'get');
        }
        Map<String, Object> reply = send('POST', '/payment_links', JSON.serialize(body));
        return toLink(reply);
    }

    // An order for the in-page checkout (the Razorpay window that opens on our own page). The window needs the order
    // id; the amount is fixed here, on the server, so the browser cannot change the price. reference is our own
    // unique id (Payment__c.Reference__c, 40 characters at most for Razorpay's receipt).
    public static PaymentLink createOrder(Long amountPaise, String reference) {
        Map<String, Object> reply = send('POST', '/orders', JSON.serialize(new Map<String, Object>{
            'amount' => amountPaise,
            'currency' => 'INR',
            'receipt' => reference
        }));
        PaymentLink l = new PaymentLink();
        l.id = (String) reply.get('id');
        l.status = (String) reply.get('status');
        return l;
    }

    // The current state of a payment link or an order. The server asks Razorpay itself, so nothing the browser
    // sends (a return URL, a signature) is trusted for deciding whether money arrived.
    // An id starting "order_" is an in-page checkout order; anything else is a payment link.
    public static PaymentLink getPaymentLink(String linkId) {
        if (String.isBlank(linkId)) {
            throw new RazorpayException('No payment link given.');
        }
        if (linkId.startsWith('order_')) {
            return getOrder(linkId);
        }
        return toLink(send('GET', '/payment_links/' + EncodingUtil.urlEncode(linkId, 'UTF-8'), null));
    }

    // An order is paid when one of its payments is captured. A payment that is only authorized (an account set to
    // capture by hand) is captured here, so the money is really taken and the order turns paid.
    private static PaymentLink getOrder(String orderId) {
        String enc = EncodingUtil.urlEncode(orderId, 'UTF-8');
        Map<String, Object> order = send('GET', '/orders/' + enc, null);
        PaymentLink l = new PaymentLink();
        l.id = orderId;
        // Razorpay says created (nothing tried), attempted (tried, not paid) or paid; we call both unpaid ones created
        l.status = order.get('status') == 'paid' ? 'paid' : 'created';
        Object amount = order.get('amount');
        Map<String, Object> reply = send('GET', '/orders/' + enc + '/payments', null);
        Object items = reply.get('items');
        if (items instanceof List<Object>) {
            for (Object o : (List<Object>) items) {
                Map<String, Object> p = (Map<String, Object>) o;
                if (p.get('status') == 'authorized' && amount != null && l.paymentId == null) {
                    send('POST', '/payments/' + EncodingUtil.urlEncode((String) p.get('id'), 'UTF-8') + '/capture',
                        JSON.serialize(new Map<String, Object>{ 'amount' => amount, 'currency' => 'INR' }));
                    p.put('status', 'captured');
                }
                if (p.get('status') == 'captured') {
                    l.paymentId = (String) p.get('id');
                    l.status = 'paid';
                }
            }
        }
        return l;
    }

    // Returns the refund id. amountPaise is the full amount to give back.
    public static String refund(String razorpayPaymentId, Long amountPaise) {
        if (String.isBlank(razorpayPaymentId)) {
            throw new RazorpayException('No payment to refund.');
        }
        Map<String, Object> reply = send('POST', '/payments/' + EncodingUtil.urlEncode(razorpayPaymentId, 'UTF-8') + '/refund',
            JSON.serialize(new Map<String, Object>{ 'amount' => amountPaise }));
        return (String) reply.get('id');
    }

    // A webhook is genuine when its X-Razorpay-Signature header equals the HMAC-SHA256 (hex) of the raw
    // request body made with the webhook secret.
    public static Boolean isWebhookSignatureValid(String rawBody, String signature, String secret) {
        if (String.isBlank(rawBody) || String.isBlank(signature) || String.isBlank(secret)) {
            return false;
        }
        String expected = EncodingUtil.convertToHex(
            Crypto.generateMac('HmacSHA256', Blob.valueOf(rawBody), Blob.valueOf(secret)));
        return sameText(expected, signature.trim().toLowerCase());
    }

    // Rupees to paise without floating-point surprises: 49.5 -> 4950.
    public static Long toPaise(Decimal rupees) {
        return (rupees * 100).round(System.RoundingMode.HALF_UP);
    }

    // Razorpay uses HTTP Basic: Key ID as the user name, Key Secret as the password.
    @TestVisible private static String authHeader() {
        PaymentService.Config cfg = PaymentService.config();
        if (String.isBlank(cfg.keyId) || String.isBlank(cfg.keySecret)) {
            throw new RazorpayException('Razorpay keys are not set up yet.');
        }
        return 'Basic ' + EncodingUtil.base64Encode(Blob.valueOf(cfg.keyId + ':' + cfg.keySecret));
    }

    private static Map<String, Object> send(String method, String path, String body) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(BASE + path);
        req.setMethod(method);
        req.setTimeout(TIMEOUT_MS);
        req.setHeader('Authorization', authHeader());
        req.setHeader('Content-Type', 'application/json');
        if (body != null) {
            req.setBody(body);
        }
        HttpResponse res = new Http().send(req);
        Map<String, Object> reply = new Map<String, Object>();
        if (String.isNotBlank(res.getBody())) {
            try {
                reply = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            } catch (Exception e) {
                throw new RazorpayException('Razorpay sent a reply we could not read (HTTP ' + res.getStatusCode() + ').');
            }
        }
        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            Object err = reply.get('error');
            String why = err instanceof Map<String, Object> ? (String) ((Map<String, Object>) err).get('description') : null;
            throw new RazorpayException('Razorpay said no (HTTP ' + res.getStatusCode() + '): ' + (why == null ? 'unknown error' : why));
        }
        return reply;
    }

    private static PaymentLink toLink(Map<String, Object> reply) {
        PaymentLink l = new PaymentLink();
        l.id = (String) reply.get('id');
        l.shortUrl = (String) reply.get('short_url');
        l.status = (String) reply.get('status');
        Object payments = reply.get('payments');
        if (payments instanceof List<Object>) {
            for (Object o : (List<Object>) payments) {
                Map<String, Object> p = (Map<String, Object>) o;
                if (p.get('status') == 'captured' || l.paymentId == null) {
                    l.paymentId = (String) p.get('payment_id');
                }
            }
        }
        return l;
    }

    // Compare without stopping at the first difference.
    private static Boolean sameText(String a, String b) {
        if (a.length() != b.length()) {
            return false;
        }
        Integer diff = 0;
        for (Integer i = 0; i < a.length(); i++) {
            diff |= a.charAt(i) ^ b.charAt(i);
        }
        return diff == 0;
    }
}
