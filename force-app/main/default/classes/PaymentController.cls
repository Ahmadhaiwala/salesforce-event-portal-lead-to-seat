// What the registration page calls for online payment. A thin layer over PaymentService:
//   getPaymentSettings  is payment switched on? (the page then sends priced bookings through payment)
//   startPayment        security check, then the payment link; the visitor is sent to Razorpay to pay
//   completePayment     the visitor came back from Razorpay: confirm with Razorpay and make the booking
// "without sharing" and API 62.0 for the same guest-user reasons as RegistrationHandler.
public without sharing class PaymentController {

    public class PaymentSettings {
        @AuraEnabled public Boolean enabled;
    }

    @AuraEnabled(cacheable=true)
    public static PaymentSettings getPaymentSettings() {
        PaymentSettings s = new PaymentSettings();
        s.enabled = PaymentService.config().enabled;
        return s;
    }

    @AuraEnabled
    public static PaymentService.PaymentStart startPayment(RegistrationHandler.CandidateInput input) {
        try {
            // Every payment link costs a call to Razorpay and a saved row, so it needs the visit pass earned
            // from the security check when the site was opened (the check is not asked again here).
            String problem = TurnstileVerifier.checkVisit(input == null ? null : input.visitPass);
            if (problem != null) {
                throw fail(problem);
            }
            return PaymentService.createPayment(input);
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw fail(e.getMessage());
        }
    }

    @AuraEnabled
    public static RegistrationHandler.RegistrationResult completePayment(String linkId) {
        try {
            return PaymentService.complete(linkId);
        } catch (Exception e) {
            throw fail(e.getMessage());
        }
    }

    private static AuraHandledException fail(String msg) {
        AuraHandledException e = new AuraHandledException(msg);
        e.setMessage(msg);
        return e;
    }
}
