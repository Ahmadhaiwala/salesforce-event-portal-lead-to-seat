/**
 * Tests for the Razorpay webhook: a forged call does nothing, a genuine "paid" call books the seats once,
 * and calls that are not about a payment of ours are ignored.
 */
@IsTest
private class RazorpayWebhookTest {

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
        Product2 ev = new Product2(Name = 'Hook Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10),
            Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false);
        insert ev;
        insert new PricebookEntry(Pricebook2Id = Test.getStandardPricebookId(), Product2Id = ev.Id, UnitPrice = 30, IsActive = true);
        insert new PricebookEntry(Pricebook2Id = book.Id, Product2Id = ev.Id, UnitPrice = 30, IsActive = true);
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Hana';
        i.lastName = 'Hook';
        i.email = 'hana@hook.test';
        i.eventId = ev.Id;
        i.seatCount = 2;
        insert new Payment__c(Status__c = 'Created', Event__c = ev.Id, Seat_Count__c = 2, Email__c = 'hana@hook.test',
            Amount__c = 60, Reference__c = 'REFHOOK1', Razorpay_Link_Id__c = 'plink_HOOK1', Request_JSON__c = JSON.serialize(i));
        insert new Payment__c(Status__c = 'Created', Event__c = ev.Id, Seat_Count__c = 2, Email__c = 'hana@hook.test',
            Amount__c = 60, Reference__c = 'REFHOOK2', Razorpay_Link_Id__c = 'order_HOOK2', Request_JSON__c = JSON.serialize(i));
    }

    private static String paidBody(String linkId) {
        return '{"event":"payment_link.paid","payload":{"payment_link":{"entity":{"id":"' + linkId + '","status":"paid"}},'
            + '"payment":{"entity":{"id":"pay_HOOK1"}}}}';
    }

    private static String sign(String body) {
        return EncodingUtil.convertToHex(Crypto.generateMac('HmacSHA256', Blob.valueOf(body), Blob.valueOf('whsec_test')));
    }

    @IsTest
    static void aGenuinePaidCallBooksTheSeatsOnce() {
        PaymentService.testConfig = paymentsOn();
        String body = paidBody('plink_HOOK1');
        Assert.areEqual(200, RazorpayWebhook.process(body, sign(body)));
        Assert.areEqual(200, RazorpayWebhook.process(body, sign(body)), 'Razorpay may send it again');

        Payment__c p = [SELECT Status__c, Razorpay_Payment_Id__c, Opportunity__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_HOOK1'];
        Assert.areEqual('Booked', p.Status__c);
        Assert.areEqual('pay_HOOK1', p.Razorpay_Payment_Id__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'hana@hook.test'], 'one booking, not two');
        Assert.areEqual(8, [SELECT Remaining_Seats__c FROM Product2 WHERE Name = 'Hook Event'].Remaining_Seats__c);
    }

    // the payment window on the page pays an order: Razorpay then sends order.paid
    @IsTest
    static void anOrderPaidCallBooksTheSeats() {
        PaymentService.testConfig = paymentsOn();
        String body = '{"event":"order.paid","payload":{"order":{"entity":{"id":"order_HOOK2","status":"paid"}},'
            + '"payment":{"entity":{"id":"pay_HOOK2"}}}}';
        Assert.areEqual(200, RazorpayWebhook.process(body, sign(body)));
        Payment__c p = [SELECT Status__c, Razorpay_Payment_Id__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'order_HOOK2'];
        Assert.areEqual('Booked', p.Status__c);
        Assert.areEqual('pay_HOOK2', p.Razorpay_Payment_Id__c);
    }

    @IsTest
    static void aCallWithTheWrongSignatureDoesNothing() {
        PaymentService.testConfig = paymentsOn();
        String body = paidBody('plink_HOOK1');
        Assert.areEqual(400, RazorpayWebhook.process(body, 'deadbeef'));
        Assert.areEqual(400, RazorpayWebhook.process(body, null));
        Assert.areEqual('Created', [SELECT Status__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_HOOK1'].Status__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'hana@hook.test']);
    }

    @IsTest
    static void nothingHappensWhilePaymentsAreOff() {
        String body = paidBody('plink_HOOK1');
        Assert.areEqual(400, RazorpayWebhook.process(body, sign(body)));
        Assert.areEqual('Created', [SELECT Status__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_HOOK1'].Status__c);
    }

    @IsTest
    static void otherEventsAndStrangersAreIgnoredButAcknowledged() {
        PaymentService.testConfig = paymentsOn();
        String other = '{"event":"payment.failed","payload":{}}';
        Assert.areEqual(200, RazorpayWebhook.process(other, sign(other)));
        String stranger = paidBody('plink_NOT_OURS');
        Assert.areEqual(200, RazorpayWebhook.process(stranger, sign(stranger)), 'not ours: nothing to retry');
        String noLink = '{"event":"payment_link.paid","payload":{}}';
        Assert.areEqual(200, RazorpayWebhook.process(noLink, sign(noLink)));
        Assert.areEqual('Created', [SELECT Status__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_HOOK1'].Status__c);
    }

    @IsTest
    static void garbageThatIsSignedIsAskedToBeRetried() {
        PaymentService.testConfig = paymentsOn();
        String junk = 'not json at all';
        Assert.areEqual(500, RazorpayWebhook.process(junk, sign(junk)));
    }

    @IsTest
    static void theEndpointAnswersThroughTheRestContext() {
        PaymentService.testConfig = paymentsOn();
        String body = paidBody('plink_HOOK1');
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/razorpay/webhook';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(body);
        req.addHeader('X-Razorpay-Signature', sign(body));
        RestContext.request = req;
        RestContext.response = new RestResponse();
        RazorpayWebhook.receive();
        Assert.areEqual(200, RestContext.response.statusCode);
        Assert.areEqual('Booked', [SELECT Status__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_HOOK1'].Status__c);
    }
}
