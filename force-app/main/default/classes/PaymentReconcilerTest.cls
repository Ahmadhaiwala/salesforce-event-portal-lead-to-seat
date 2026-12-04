/**
 * Tests for the payment safety net: a payment that was paid but never confirmed gets booked, an expired one is
 * closed, fresh ones and finished ones are left alone, nothing happens while payments are off, and the schedule
 * is made once. Razorpay is mocked.
 */
@IsTest
private class PaymentReconcilerTest {

    private static String linkState = 'paid';

    private class RzpMock implements HttpCalloutMock {
        private String state;
        public Integer asked = 0;
        public RzpMock(String state) {
            this.state = state;
        }
        public HttpResponse respond(HttpRequest req) {
            asked++;
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            String id = req.getEndpoint().substring(req.getEndpoint().lastIndexOf('/') + 1);
            String payments = state == 'paid' ? ',"payments":[{"payment_id":"pay_RECON1","status":"captured"}]' : '';
            res.setBody('{"id":"' + id + '","status":"' + state + '"' + payments + '}');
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
        Product2 ev = new Product2(Name = 'Recon Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10),
            Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false);
        insert ev;
        insert new PricebookEntry(Pricebook2Id = Test.getStandardPricebookId(), Product2Id = ev.Id, UnitPrice = 25, IsActive = true);
        insert new PricebookEntry(Pricebook2Id = book.Id, Product2Id = ev.Id, UnitPrice = 25, IsActive = true);
        List<Payment__c> rows = new List<Payment__c>();
        for (String n : new List<String>{ 'OLD', 'FRESH' }) {
            RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
            i.firstName = n;
            i.lastName = 'Payer';
            i.email = n.toLowerCase() + '@recon.test';
            i.eventId = ev.Id;
            i.seatCount = 2;
            rows.add(new Payment__c(Status__c = 'Created', Event__c = ev.Id, Seat_Count__c = 2, Email__c = i.email, Amount__c = 50,
                Reference__c = 'REF' + n, Razorpay_Link_Id__c = 'plink_' + n, Request_JSON__c = JSON.serialize(i)));
        }
        insert rows;
    }

    // the OLD payment was started 10 minutes ago, the FRESH one just now
    private static void ageTheOldOne() {
        Test.setCreatedDate([SELECT Id FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_OLD'].Id, Datetime.now().addMinutes(-10));
    }

    private static Payment__c reload(String linkId) {
        return [SELECT Status__c, Razorpay_Payment_Id__c, Opportunity__c FROM Payment__c WHERE Razorpay_Link_Id__c = :linkId];
    }

    @IsTest
    static void aPaymentPaidButNeverConfirmedGetsBooked() {
        PaymentService.testConfig = paymentsOn();
        ageTheOldOne();
        RzpMock mock = new RzpMock('paid');
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        Integer handed = PaymentReconciler.checkOpenPayments();
        Test.stopTest();

        Assert.areEqual(1, handed, 'only the old one: the fresh one is left for the visitor to come back to');
        Payment__c p = reload('plink_OLD');
        Assert.areEqual('Booked', p.Status__c);
        Assert.areEqual('pay_RECON1', p.Razorpay_Payment_Id__c);
        Assert.areEqual('Confirmed', [SELECT Registration_Status__c FROM Opportunity WHERE Id = :p.Opportunity__c].Registration_Status__c);
        Assert.areEqual('Created', reload('plink_FRESH').Status__c);
        Assert.areEqual(8, [SELECT Remaining_Seats__c FROM Product2 WHERE Name = 'Recon Event'].Remaining_Seats__c);
    }

    @IsTest
    static void runningItAgainDoesNotBookTwice() {
        PaymentService.testConfig = paymentsOn();
        ageTheOldOne();
        Test.setMock(HttpCalloutMock.class, new RzpMock('paid'));
        Test.startTest();
        PaymentReconciler.checkOpenPayments();
        Test.stopTest();
        Assert.areEqual(0, PaymentReconciler.checkOpenPayments(), 'a booked payment is no longer open');
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'old@recon.test']);
    }

    @IsTest
    static void anExpiredLinkIsClosedSoItsSeatsAreFree() {
        PaymentService.testConfig = paymentsOn();
        ageTheOldOne();
        Test.setMock(HttpCalloutMock.class, new RzpMock('expired'));
        Test.startTest();
        PaymentReconciler.checkOpenPayments();
        Test.stopTest();
        Assert.areEqual('Expired', reload('plink_OLD').Status__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'old@recon.test']);
    }

    @IsTest
    static void aLinkStillWaitingForThePayerIsLeftAlone() {
        PaymentService.testConfig = paymentsOn();
        ageTheOldOne();
        Test.setMock(HttpCalloutMock.class, new RzpMock('created'));
        Test.startTest();
        PaymentReconciler.checkOpenPayments();
        Test.stopTest();
        Assert.areEqual('Created', reload('plink_OLD').Status__c);
    }

    @IsTest
    static void nothingIsCheckedWhilePaymentsAreOff() {
        ageTheOldOne();
        Assert.areEqual(0, PaymentReconciler.checkOpenPayments());
    }

    @IsTest
    static void veryOldPaymentsAreNotChecked() {
        PaymentService.testConfig = paymentsOn();
        Test.setCreatedDate([SELECT Id FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_OLD'].Id,
            Datetime.now().addHours(-(PaymentReconciler.LOOK_BACK_HOURS + 1)));
        Assert.areEqual(0, PaymentReconciler.checkOpenPayments());
    }

    @IsTest
    static void aRazorpayOutageLeavesThePaymentForTheNextRun() {
        PaymentService.testConfig = paymentsOn();
        ageTheOldOne();
        Test.setMock(HttpCalloutMock.class, new DownMock());
        Test.startTest();
        PaymentReconciler.checkOpenPayments();
        Test.stopTest();
        Assert.areEqual('Created', reload('plink_OLD').Status__c);
    }

    private class DownMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(500);
            res.setBody('{"error":{"description":"Down"}}');
            return res;
        }
    }

    @IsTest
    static void theScheduledJobRunsTheCheck() {
        PaymentService.testConfig = paymentsOn();
        ageTheOldOne();
        Test.setMock(HttpCalloutMock.class, new RzpMock('paid'));
        Test.startTest();
        new PaymentReconciler().execute(null);
        Test.stopTest();
        Assert.areEqual('Booked', reload('plink_OLD').Status__c);
    }

    @IsTest
    static void scheduleMakesTwelveJobsOnlyOnce() {
        Test.startTest();
        Assert.areEqual(12, PaymentReconciler.schedule());
        Assert.areEqual(0, PaymentReconciler.schedule(), 'running it again adds nothing');
        Test.stopTest();
        Assert.areEqual(12, [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name LIKE 'Razorpay payment check :%']);
    }
}
