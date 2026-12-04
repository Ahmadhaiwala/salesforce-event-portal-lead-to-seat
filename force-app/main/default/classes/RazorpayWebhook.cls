// Razorpay tells us a payment link was paid even if the visitor closed the tab before coming back.
// Address (once guest access to this class is given, see docs/RAZORPAY_SETUP.md):
//   https://<site domain>/<site path>/services/apexrest/razorpay/webhook
// Every call is checked against the webhook secret (HMAC of the raw body in X-Razorpay-Signature), so a
// forged call does nothing. It uses the same markPaid as the visitor's return, which is safe to run twice.
@RestResource(urlMapping='/razorpay/webhook')
global without sharing class RazorpayWebhook {

    @HttpPost
    global static void receive() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;
        String body = req.requestBody == null ? '' : req.requestBody.toString();
        String signature = req.headers.get('X-Razorpay-Signature');
        if (signature == null) {
            signature = req.headers.get('x-razorpay-signature');
        }
        res.statusCode = process(body, signature);
        res.responseBody = Blob.valueOf(res.statusCode == 200 ? 'ok' : 'not accepted');
    }

    // 200 = handled or safely ignored (Razorpay stops retrying), 400 = not genuine, 500 = try again later.
    @TestVisible
    private static Integer process(String body, String signature) {
        PaymentService.Config cfg = PaymentService.config();
        if (!cfg.enabled || !RazorpayClient.isWebhookSignatureValid(body, signature, cfg.webhookSecret)) {
            return 400;
        }
        try {
            Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped(body);
            if (root.get('event') != 'payment_link.paid') {
                return 200;
            }
            String linkId = entityId(root, 'payment_link');
            if (String.isBlank(linkId)) {
                return 200;
            }
            PaymentService.markPaid(linkId, entityId(root, 'payment'));
            return 200;
        } catch (PaymentService.PaymentException e) {
            // not one of our payments: nothing to retry
            return 200;
        } catch (Exception e) {
            return 500;
        }
    }

    private static String entityId(Map<String, Object> root, String key) {
        Object payload = root.get('payload');
        if (!(payload instanceof Map<String, Object>)) {
            return null;
        }
        Object part = ((Map<String, Object>) payload).get(key);
        if (!(part instanceof Map<String, Object>)) {
            return null;
        }
        Object entity = ((Map<String, Object>) part).get('entity');
        if (!(entity instanceof Map<String, Object>)) {
            return null;
        }
        return (String) ((Map<String, Object>) entity).get('id');
    }
}
