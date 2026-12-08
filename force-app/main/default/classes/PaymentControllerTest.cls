/**
 * Tests for what the registration page calls: the settings, starting a payment (with the security check first),
 * and coming back from Razorpay. Razorpay is mocked.
 */
@IsTest
private class PaymentControllerTest {

    private class RzpMock implements HttpCalloutMock {
        public Integer calls = 0;
        public HttpResponse respond(HttpRequest req) {
            calls++;
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            if (req.getMethod() == 'POST') {
                res.setBody('{"id":"plink_CTRL1","short_url":"https://rzp.io/i/ctrl1","status":"created"}');
            } else {
                res.setBody('{"id":"plink_CTRL1","status":"created"}');
            }
            return res;
        }
    }

    private static PaymentService.Config paymentsOn() {
        PaymentService.Config c = new PaymentService.Config();
        c.enabled = true;
        c.keyId = 'rzp_test_key';
        c.keySecret = 'test_secret';
        c.webhookSecret = 'whsec_test';
        c.returnUrl = 'https://site.example.com/';
        return c;
    }

    @TestSetup
    static void setup() {
        Pricebook2 book = new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true);
        insert book;
        Product2 ev = new Product2(Name = 'Ctrl Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10),
            Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false);
        insert ev;
        insert new PricebookEntry(Pricebook2Id = Test.getStandardPricebookId(), Product2Id = ev.Id, UnitPrice = 20, IsActive = true);
        insert new PricebookEntry(Pricebook2Id = book.Id, Product2Id = ev.Id, UnitPrice = 20, IsActive = true);
    }

    private static RegistrationHandler.CandidateInput form() {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Cy';
        i.lastName = 'Ctrl';
        i.email = 'cy@ctrl.test';
        i.eventId = [SELECT Id FROM Product2 WHERE Name = 'Ctrl Event'].Id;
        i.seatCount = 2;
        return i;
    }

    @IsTest
    static void settingsShowWhetherPaymentIsOn() {
        Assert.isFalse(PaymentController.getPaymentSettings().enabled, 'off unless switched on');
        PaymentService.testConfig = paymentsOn();
        Assert.isTrue(PaymentController.getPaymentSettings().enabled);
    }

    @IsTest
    static void startPaymentReturnsTheLinkToSendTheVisitorTo() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Test.startTest();
        PaymentService.PaymentStart s = PaymentController.startPayment(form());
        Test.stopTest();
        Assert.areEqual(40, s.amount);
        Assert.areEqual('plink_CTRL1', s.orderId, 'the id Razorpay gave, for the payment window');
    }

    @IsTest
    static void startPaymentNeedsTheSecurityCheckWhenItIsOn() {
        PaymentService.testConfig = paymentsOn();
        TurnstileVerifier.Config t = new TurnstileVerifier.Config();
        t.enabled = true;
        t.siteKey = 'site';
        t.secret = 'secret';
        TurnstileVerifier.testConfig = t;
        RzpMock mock = new RzpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        try {
            PaymentController.startPayment(form());   // no token
            Assert.fail('a visitor who skipped the check must not get a payment link');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('security check'), e.getMessage());
        }
        Assert.areEqual(0, mock.calls, 'Razorpay is never asked');
        Assert.areEqual(0, [SELECT COUNT() FROM Payment__c]);
    }

    @IsTest
    static void startPaymentWithTheVisitPassNeedsNoSecondCheck() {
        PaymentService.testConfig = paymentsOn();
        TurnstileVerifier.Config t = new TurnstileVerifier.Config();
        t.enabled = true;
        t.siteKey = 'site';
        t.secret = 'secret';
        TurnstileVerifier.testConfig = t;
        RzpMock mock = new RzpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        RegistrationHandler.CandidateInput input = form();
        input.visitPass = TurnstileVerifier.makeVisitPass();
        Test.startTest();
        PaymentService.PaymentStart s = PaymentController.startPayment(input);
        Test.stopTest();
        Assert.areEqual('plink_CTRL1', s.orderId, 'the id Razorpay gave, for the payment window');
    }

    @IsTest
    static void startPaymentTurnsProblemsIntoAMessageForThePage() {
        // payments are off
        try {
            PaymentController.startPayment(form());
            Assert.fail('payments are off');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('not switched on'), e.getMessage());
        }
    }

    @IsTest
    static void completePaymentReportsAPaymentThatHasNotArrived() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentController.completePayment('plink_CTRL1');
        Test.stopTest();
        Assert.areEqual('PENDING_PAYMENT', r.outcome);
    }

    @IsTest
    static void completePaymentWithNoLinkGivesAMessage() {
        PaymentService.testConfig = paymentsOn();
        try {
            PaymentController.completePayment('');
            Assert.fail('a link is needed');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('No payment link'), e.getMessage());
        }
    }
}
