/**
 * Tests for online payment (Razorpay), with Razorpay mocked: starting a payment, the visitor coming back,
 * turning a payment into a booking (once only), the sold-out refund, the "pay first" rule, and webhook signatures.
 * Test data is made in @TestSetup because Salesforce does not allow a callout after a save in the same transaction.
 */
@IsTest
private class PaymentServiceTest {

    // ---------- a pretend Razorpay ----------
    private class RzpMock implements HttpCalloutMock {
        public Boolean failCreate = false;
        public HttpRequest lastCreate;
        public HttpRequest lastRefund;
        public Integer created = 0;
        public Integer captures = 0;

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            String url = req.getEndpoint();
            if (req.getMethod() == 'POST' && url.endsWith('/orders')) {
                lastCreate = req;
                if (failCreate) {
                    res.setStatusCode(400);
                    res.setBody('{"error":{"description":"Amount is too small"}}');
                    return res;
                }
                created++;
                res.setStatusCode(200);
                res.setBody('{"id":"order_NEW' + created + '","status":"created"}');
            } else if (req.getMethod() == 'GET' && url.contains('/orders/') && url.endsWith('/payments')) {
                String payStatus = orderPayment == null ? '' : '{"id":"pay_ORD1","status":"' + orderPayment + '"}';
                res.setStatusCode(200);
                res.setBody('{"items":[' + payStatus + ']}');
            } else if (req.getMethod() == 'GET' && url.contains('/orders/')) {
                res.setStatusCode(200);
                res.setBody('{"id":"order_X","amount":4950,"status":"' + (orderPayment == 'captured' ? 'paid' : 'attempted') + '"}');
            } else if (req.getMethod() == 'POST' && url.endsWith('/capture')) {
                captures++;
                res.setStatusCode(200);
                res.setBody('{"id":"pay_ORD1","status":"captured"}');
            } else if (req.getMethod() == 'POST' && url.endsWith('/payment_links')) {
                lastCreate = req;
                if (failCreate) {
                    res.setStatusCode(400);
                    res.setBody('{"error":{"description":"Amount is too small"}}');
                    return res;
                }
                created++;
                res.setStatusCode(200);
                res.setBody('{"id":"plink_NEW' + created + '","short_url":"https://rzp.io/i/new' + created + '","status":"created"}');
            } else if (req.getMethod() == 'GET' && url.contains('/payment_links/')) {
                String id = url.substring(url.lastIndexOf('/') + 1);
                res.setStatusCode(200);
                String payments = linkStatus == 'paid' ? ',"payments":[{"payment_id":"pay_TEST1","status":"captured"}]' : '';
                res.setBody('{"id":"' + id + '","status":"' + linkStatus + '"' + payments + '}');
            } else if (req.getMethod() == 'POST' && url.endsWith('/refund')) {
                lastRefund = req;
                res.setStatusCode(200);
                res.setBody('{"id":"rfnd_TEST1","status":"processed"}');
            } else {
                res.setStatusCode(404);
                res.setBody('{"error":{"description":"Not mocked"}}');
            }
            return res;
        }
    }

    // a Razorpay that is down
    private class DownMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(500);
            res.setBody('{"error":{"description":"Down for maintenance"}}');
            return res;
        }
    }

    private static String linkStatus = 'created';
    // the state of the one payment on an order: captured, authorized, or null for none yet
    private static String orderPayment;

    private static PaymentService.Config paymentsOn() {
        PaymentService.Config c = new PaymentService.Config();
        c.enabled = true;
        c.keyId = 'rzp_test_key';
        c.keySecret = 'test_secret';
        c.returnUrl = 'https://site.example.com/';
        c.webhookSecret = 'whsec_test';
        return c;
    }

    // ---------- data ----------
    @TestSetup
    static void setup() {
        Pricebook2 book = new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true);
        insert book;
        List<Product2> events = new List<Product2>{
            new Product2(Name = 'Priced Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Tiny Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 1, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Free Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'No Price Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false)
        };
        insert events;
        Map<String, Decimal> prices = new Map<String, Decimal>{ 'Priced Event' => 49.50, 'Tiny Event' => 100, 'Free Event' => 0 };
        List<PricebookEntry> standard = new List<PricebookEntry>();
        List<PricebookEntry> custom = new List<PricebookEntry>();
        for (Product2 ev : events) {
            if (prices.containsKey(ev.Name)) {
                standard.add(new PricebookEntry(Pricebook2Id = Test.getStandardPricebookId(), Product2Id = ev.Id, UnitPrice = prices.get(ev.Name), IsActive = true));
                custom.add(new PricebookEntry(Pricebook2Id = book.Id, Product2Id = ev.Id, UnitPrice = prices.get(ev.Name), IsActive = true));
            }
        }
        insert standard;
        insert custom;

        Id pricedId = [SELECT Id FROM Product2 WHERE Name = 'Priced Event'].Id;
        Id tinyId = [SELECT Id FROM Product2 WHERE Name = 'Tiny Event'].Id;
        Id freeId = [SELECT Id FROM Product2 WHERE Name = 'Free Event'].Id;

        // someone already booked, and someone took the only seat of the tiny event
        Contact already = new Contact(FirstName = 'Al', LastName = 'Ready', Email = 'already@pay.test');
        Contact taken = new Contact(FirstName = 'Tia', LastName = 'Ken', Email = 'taken@pay.test');
        insert new List<Contact>{ already, taken };
        insert new List<Opportunity>{
            new Opportunity(Name = 'Already booked', StageName = 'Closed Won', CloseDate = Date.today().addDays(10), Event__c = pricedId,
                Attendee__c = already.Id, Seat_Count__c = 1, Registration_Status__c = 'Confirmed'),
            new Opportunity(Name = 'Took the seat', StageName = 'Closed Won', CloseDate = Date.today().addDays(10), Event__c = tinyId,
                Attendee__c = taken.Id, Seat_Count__c = 1, Registration_Status__c = 'Confirmed')
        };

        // payments waiting for the visitor (already created with Razorpay)
        insert new List<Payment__c>{
            payment('plink_PAID1', pricedId, 2, 'pay1@pay.test', 99, 'Pat', 'One'),
            payment('plink_SOLD1', tinyId, 1, 'late@pay.test', 100, 'Lee', 'Late'),
            payment('plink_WAIT1', pricedId, 1, 'pay3@pay.test', 49.50, 'Wes', 'Waiting'),
            payment('plink_EXP1', pricedId, 1, 'pay4@pay.test', 49.50, 'Eve', 'Expired'),
            payment('plink_DUP1', pricedId, 1, 'already@pay.test', 49.50, 'Al', 'Ready'),
            payment('order_PAID1', pricedId, 1, 'ord@pay.test', 49.50, 'Olive', 'Order'),
            payment('order_WAIT1', freeId, 1, 'ord2@pay.test', 49.50, 'Wil', 'Order')
        };
        // the order payments must not hold seats in the hold-counting tests: the paid one is old, the waiting one is on another event
        Test.setCreatedDate([SELECT Id FROM Payment__c WHERE Razorpay_Link_Id__c = 'order_PAID1'].Id, Datetime.now().addHours(-2));
    }

    private static Payment__c payment(String linkId, Id eventId, Integer seats, String email, Decimal amount, String first, String last) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = first;
        i.lastName = last;
        i.email = email;
        i.eventId = eventId;
        i.seatCount = seats;
        return new Payment__c(
            Status__c = 'Created', Event__c = eventId, Seat_Count__c = seats, Email__c = email, Amount__c = amount,
            Reference__c = 'REF' + linkId, Razorpay_Link_Id__c = linkId, Request_JSON__c = JSON.serialize(i)
        );
    }

    private static Id eventId(String name) {
        return [SELECT Id FROM Product2 WHERE Name = :name].Id;
    }

    private static RegistrationHandler.CandidateInput formFor(String eventName, String email, Integer seats) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Ravi';
        i.lastName = 'Payer';
        i.email = email;
        i.eventId = eventId(eventName);
        i.seatCount = seats;
        i.visitPass = 'a-visit-pass';
        return i;
    }

    private static Payment__c reload(String linkId) {
        return [SELECT Status__c, Opportunity__c, Razorpay_Payment_Id__c, Refund_Id__c, Failure_Reason__c, Amount__c, Paid_On__c
                FROM Payment__c WHERE Razorpay_Link_Id__c = :linkId];
    }

    // ---------- starting a payment ----------
    @IsTest
    static void startingAPaymentMakesAnOrderAndSavesTheDetailsButNoBooking() {
        PaymentService.testConfig = paymentsOn();
        RzpMock mock = new RzpMock();
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        PaymentService.PaymentStart s = PaymentService.createPayment(formFor('Priced Event', 'ravi@pay.test', 3));
        Test.stopTest();

        Assert.areEqual(148.50, s.amount, '3 seats x 49.50, worked out on the server');
        Assert.areEqual('order_NEW1', s.orderId, 'the payment window opens with this order');
        Assert.areEqual('rzp_test_key', s.keyId);
        Assert.areEqual(14850, s.amountPaise);
        Assert.isNull(s.payUrl, 'no redirect to Razorpay any more');
        Assert.isTrue(mock.lastCreate.getBody().contains('"amount":14850'), 'Razorpay is sent paise: ' + mock.lastCreate.getBody());
        Assert.isTrue(mock.lastCreate.getBody().contains('"currency":"INR"'));
        Assert.areEqual('Basic ' + EncodingUtil.base64Encode(Blob.valueOf('rzp_test_key:test_secret')), mock.lastCreate.getHeader('Authorization'), 'the call is signed with the keys from the config');
        Assert.areEqual('application/json', mock.lastCreate.getHeader('Content-Type'));

        Payment__c p = [SELECT Status__c, Amount__c, Seat_Count__c, Email__c, Razorpay_Link_Id__c, Request_JSON__c, Reference__c FROM Payment__c WHERE Id = :s.paymentId];
        Assert.areEqual('Created', p.Status__c);
        Assert.areEqual(3, p.Seat_Count__c);
        Assert.areEqual('ravi@pay.test', p.Email__c);
        Assert.areEqual('order_NEW1', p.Razorpay_Link_Id__c);
        Assert.isFalse(p.Request_JSON__c.contains('one-time-token'), 'the security token is never kept');
        Assert.isTrue(p.Request_JSON__c.contains('Ravi'));
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'ravi@pay.test'], 'nothing is booked until the money arrives');
    }

    @IsTest
    static void startingIsRefusedWhenPaymentsAreOffOrTheEventCannotBePaidFor() {
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        // off
        try { PaymentService.createPayment(formFor('Priced Event', 'a@pay.test', 1)); Assert.fail('payments are off'); }
        catch (PaymentService.PaymentException e) { Assert.isTrue(e.getMessage().contains('not switched on')); }

        PaymentService.testConfig = paymentsOn();
        // free
        try { PaymentService.createPayment(formFor('Free Event', 'b@pay.test', 1)); Assert.fail('free'); }
        catch (PaymentService.PaymentException e) { Assert.isTrue(e.getMessage().contains('free')); }
        // no price at all
        try { PaymentService.createPayment(formFor('No Price Event', 'c@pay.test', 1)); Assert.fail('no price'); }
        catch (PaymentService.PaymentException e) { Assert.isTrue(e.getMessage().contains('free')); }
        // more seats than are left (the tiny event is already taken)
        try { PaymentService.createPayment(formFor('Tiny Event', 'd@pay.test', 1)); Assert.fail('full'); }
        catch (PaymentService.PaymentException e) { Assert.isTrue(e.getMessage().contains('full')); }
        // already registered: nothing is started, the answer says what they hold so the page can offer more seats
        PaymentService.PaymentStart already = PaymentService.createPayment(formFor('Priced Event', 'already@pay.test', 1));
        Assert.isTrue(already.alreadyRegistered);
        Assert.areEqual(1, already.existingSeats);
        Assert.isNull(already.payUrl);
        Assert.areEqual(0, [SELECT COUNT() FROM Payment__c WHERE Email__c = 'already@pay.test' AND Status__c = 'Created' AND Razorpay_Link_Id__c LIKE 'plink_NEW%']);
        // seat count out of range
        try { PaymentService.createPayment(formFor('Priced Event', 'e@pay.test', 6)); Assert.fail('too many'); }
        catch (PaymentService.PaymentException e) { Assert.isTrue(e.getMessage().contains('between 1 and')); }
        // missing details
        try { PaymentService.createPayment(new RegistrationHandler.CandidateInput()); Assert.fail('empty'); }
        catch (PaymentService.PaymentException e) { Assert.isTrue(e.getMessage().contains('required')); }
    }

    @IsTest
    static void aRazorpayErrorStopsEverythingAndSavesNothing() {
        PaymentService.testConfig = paymentsOn();
        RzpMock mock = new RzpMock();
        mock.failCreate = true;
        Test.setMock(HttpCalloutMock.class, mock);
        Integer before = [SELECT COUNT() FROM Payment__c];
        Test.startTest();
        try {
            PaymentService.createPayment(formFor('Priced Event', 'f@pay.test', 1));
            Assert.fail('Razorpay said no');
        } catch (RazorpayClient.RazorpayException e) {
            Assert.isTrue(e.getMessage().contains('Amount is too small'), e.getMessage());
        }
        Test.stopTest();
        Assert.areEqual(before, [SELECT COUNT() FROM Payment__c]);
    }

    // ---------- seats held while someone pays ----------
    // The Priced Event has 10 seats and 1 booking, so 9 are free. The waiting payments made in setup hold 5 of them
    // (2 + 1 + 1 + 1), so a new visitor can start a payment for 4 seats but not 5.
    @IsTest
    static void seatsOthersArePayingForAreHeldBackFromNewPayments() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Assert.areEqual(5, PaymentService.heldSeats(eventId('Priced Event'), 'nobody@pay.test'));

        Test.startTest();
        try {
            PaymentService.createPayment(formFor('Priced Event', 'new1@pay.test', 5));
            Assert.fail('4 are free: 5 would take seats someone is paying for');
        } catch (PaymentService.PaymentException e) {
            Assert.isTrue(e.getMessage().contains('Only 4 seats are free'), e.getMessage());
        }
        PaymentService.PaymentStart ok = PaymentService.createPayment(formFor('Priced Event', 'new1@pay.test', 4));
        Test.stopTest();
        Assert.isNotNull(ok.paymentId);

        // now every free seat is held: the next visitor is told to wait, not sold a seat that may be needed
        try {
            PaymentService.createPayment(formFor('Priced Event', 'new2@pay.test', 1));
            Assert.fail('all free seats are held');
        } catch (PaymentService.PaymentException e) {
            Assert.isTrue(e.getMessage().contains('being held'), e.getMessage());
        }
    }

    @IsTest
    static void aVisitorStartingAgainDoesNotHoldSeatsAgainstThemselves() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        // pay1@pay.test already holds 2 seats; the other holds are 3, so 9 - 3 = 6 are free to them
        Assert.areEqual(3, PaymentService.heldSeats(eventId('Priced Event'), 'pay1@pay.test'));
        Test.startTest();
        PaymentService.PaymentStart s = PaymentService.createPayment(formFor('Priced Event', 'pay1@pay.test', 5));
        Test.stopTest();
        Assert.isNotNull(s.paymentId);
    }

    @IsTest
    static void aHoldEndsWhenItsPaymentLinkRunsOut() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        for (Payment__c p : [SELECT Id FROM Payment__c WHERE Status__c = 'Created']) {
            Test.setCreatedDate(p.Id, Datetime.now().addMinutes(-(PaymentService.LINK_MINUTES + 5)));
        }
        Assert.areEqual(0, PaymentService.heldSeats(eventId('Priced Event'), 'nobody@pay.test'), 'old waiting payments hold nothing');
        Test.startTest();
        PaymentService.PaymentStart s = PaymentService.createPayment(formFor('Priced Event', 'new3@pay.test', 5));
        Test.stopTest();
        Assert.isNotNull(s.paymentId);
    }

    @IsTest
    static void aPaymentThatIsDoneNoLongerHoldsSeats() {
        PaymentService.testConfig = paymentsOn();
        Integer before = PaymentService.heldSeats(eventId('Priced Event'), 'nobody@pay.test');
        Test.startTest();
        PaymentService.markPaid('plink_PAID1', 'pay_ABC');   // its 2 seats are now a real booking, not a hold
        Test.stopTest();
        Assert.areEqual(before - 2, PaymentService.heldSeats(eventId('Priced Event'), 'nobody@pay.test'));
    }

    // ---------- money arrives ----------
    @IsTest
    static void aPaidPaymentBecomesAConfirmedPaidBookingWithAnAcceptedQuote() {
        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.markPaid('plink_PAID1', 'pay_ABC');
        Test.stopTest();

        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(99, r.totalPrice);
        Payment__c p = reload('plink_PAID1');
        Assert.areEqual('Booked', p.Status__c);
        Assert.areEqual('pay_ABC', p.Razorpay_Payment_Id__c);
        Assert.isNotNull(p.Paid_On__c);
        Assert.areEqual(r.opportunityId, p.Opportunity__c);

        Opportunity opp = [SELECT Registration_Status__c, Payment_Status__c, Seat_Count__c, Amount FROM Opportunity WHERE Id = :r.opportunityId];
        Assert.areEqual('Confirmed', opp.Registration_Status__c);
        Assert.areEqual('Paid', opp.Payment_Status__c);
        Assert.areEqual(2, opp.Seat_Count__c);
        Assert.areEqual(99, opp.Amount);
        Assert.areEqual('Accepted', [SELECT Status FROM Quote WHERE OpportunityId = :r.opportunityId].Status);
        // 10 seats, 1 taken by the earlier booking, 2 more by this one
        Assert.areEqual(7, [SELECT Remaining_Seats__c FROM Product2 WHERE Name = 'Priced Event'].Remaining_Seats__c);
    }

    @IsTest
    static void confirmingTwiceNeverBooksTwice() {
        Test.startTest();
        RegistrationHandler.RegistrationResult first = PaymentService.markPaid('plink_PAID1', 'pay_ABC');
        RegistrationHandler.RegistrationResult second = PaymentService.markPaid('plink_PAID1', 'pay_ABC');
        Test.stopTest();

        Assert.areEqual('BOOKED', second.outcome);
        Assert.areEqual(first.opportunityId, second.opportunityId);
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'pay1@pay.test']);
        Assert.areEqual(7, [SELECT Remaining_Seats__c FROM Product2 WHERE Name = 'Priced Event'].Remaining_Seats__c, 'seats taken once');
    }

    @IsTest
    static void whenTheSeatsWentBeforePaymentTheMoneyIsRefunded() {
        PaymentService.testConfig = paymentsOn();   // the keys the calls are signed with
        RzpMock mock = new RzpMock();
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.markPaid('plink_SOLD1', 'pay_LATE');
        Test.stopTest();   // the refund runs here

        Assert.areEqual('REFUND', r.outcome);
        Assert.isTrue(r.message.contains('refunded'));
        Payment__c p = reload('plink_SOLD1');
        Assert.areEqual('Refunded', p.Status__c);
        Assert.areEqual('rfnd_TEST1', p.Refund_Id__c);
        Assert.isNull(p.Opportunity__c);
        Assert.isTrue(mock.lastRefund.getEndpoint().contains('/payments/pay_LATE/refund'));
        Assert.isTrue(mock.lastRefund.getBody().contains('"amount":10000'), 'the whole amount, in paise');
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity WHERE Event__r.Name = 'Tiny Event' AND Attendee__r.Email = 'late@pay.test']);
        Assert.areEqual(0, [SELECT Remaining_Seats__c FROM Product2 WHERE Name = 'Tiny Event'].Remaining_Seats__c);
    }

    @IsTest
    static void payingForSomethingYouAlreadyHaveIsRefundedToo() {
        PaymentService.testConfig = paymentsOn();   // the keys the calls are signed with
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.markPaid('plink_DUP1', 'pay_DUP');
        Test.stopTest();
        Assert.areEqual('REFUND', r.outcome);
        Assert.areEqual('Refunded', reload('plink_DUP1').Status__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'already@pay.test' AND Event__r.Name = 'Priced Event'], 'no second booking');
    }

    @IsTest
    static void aFailedRefundStaysFlaggedForSomeoneToDoByHand() {
        PaymentService.testConfig = paymentsOn();   // the keys the calls are signed with
        // no mock for the refund call: the queued job's callout fails
        Test.setMock(HttpCalloutMock.class, new DownMock());
        Test.startTest();
        PaymentService.markPaid('plink_SOLD1', 'pay_LATE');
        Test.stopTest();
        Payment__c p = reload('plink_SOLD1');
        Assert.areEqual('Needs Refund', p.Status__c);
        Assert.isTrue(p.Failure_Reason__c.contains('Refund failed'), p.Failure_Reason__c);
    }

    // ---------- the visitor comes back ----------
    @IsTest
    static void comingBackAfterPayingBooksTheSeats() {
        PaymentService.testConfig = paymentsOn();   // the keys the calls are signed with
        linkStatus = 'paid';
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.complete('plink_PAID1');
        Test.stopTest();
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual('pay_TEST1', reload('plink_PAID1').Razorpay_Payment_Id__c);
    }

    @IsTest
    static void aPaymentAlreadyBookedIsAnsweredWithoutAskingRazorpay() {
        PaymentService.testConfig = paymentsOn();
        linkStatus = 'paid';
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Test.startTest();
        Assert.areEqual('BOOKED', PaymentService.complete('plink_PAID1').outcome);
        // Razorpay goes down: the second visit still shows the booking, and no call to Razorpay is made
        Test.setMock(HttpCalloutMock.class, new DownMock());
        RegistrationHandler.RegistrationResult again = PaymentService.complete('plink_PAID1');
        Test.stopTest();
        Assert.areEqual('BOOKED', again.outcome);
        Assert.isNotNull(again.registrationName);
    }

    @IsTest
    static void comingBackBeforePayingBooksNothing() {
        PaymentService.testConfig = paymentsOn();   // the keys the calls are signed with
        linkStatus = 'created';
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.complete('plink_WAIT1');
        Test.stopTest();
        Assert.areEqual('PENDING_PAYMENT', r.outcome);
        Assert.areEqual('Created', reload('plink_WAIT1').Status__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'pay3@pay.test']);
    }

    @IsTest
    static void anExpiredLinkIsMarkedExpired() {
        PaymentService.testConfig = paymentsOn();   // the keys the calls are signed with
        linkStatus = 'expired';
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.complete('plink_EXP1');
        Test.stopTest();
        Assert.areEqual('NOT_PAID', r.outcome);
        Assert.areEqual('Expired', reload('plink_EXP1').Status__c);

        // nobody finished the booking: one Closed Lost opportunity records the lost demand
        List<Opportunity> lost = [
            SELECT Name, StageName, Registration_Status__c, Loss_Reason__c, Seat_Count__c, Payment_Status__c, Event__c
            FROM Opportunity WHERE Loss_Reason__c = 'Abandoned'
        ];
        Assert.areEqual(1, lost.size());
        Assert.areEqual('Closed Lost', lost[0].StageName);
        Assert.areEqual('Abandoned', lost[0].Registration_Status__c);
        Assert.areEqual('Unpaid', lost[0].Payment_Status__c);
        Assert.areEqual(1, lost[0].Seat_Count__c);
        Assert.areEqual([SELECT Id FROM Product2 WHERE Name = 'Priced Event'].Id, lost[0].Event__c);
        Assert.isTrue(lost[0].Name.startsWith('Eve Expired'), lost[0].Name);
    }

    // ---------- the payment window on the page: an order, not a link ----------
    @IsTest
    static void anOrderWithACapturedPaymentBooksTheSeats() {
        PaymentService.testConfig = paymentsOn();
        orderPayment = 'captured';
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.complete('order_PAID1');
        Test.stopTest();
        Assert.areEqual('pay_ORD1', reload('order_PAID1').Razorpay_Payment_Id__c);
        Assert.areEqual('BOOKED', r.outcome);
    }

    @IsTest
    static void anOrderWithNoPaymentYetBooksNothing() {
        PaymentService.testConfig = paymentsOn();
        orderPayment = null;
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.complete('order_WAIT1');
        Test.stopTest();
        Assert.areEqual('PENDING_PAYMENT', r.outcome);
        Assert.areEqual('Created', reload('order_WAIT1').Status__c);
    }

    @IsTest
    static void aPaymentThatIsOnlyAuthorizedIsCapturedFirst() {
        PaymentService.testConfig = paymentsOn();
        orderPayment = 'authorized';
        RzpMock mock = new RzpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        RazorpayClient.PaymentLink l = RazorpayClient.getPaymentLink('order_AUTH1');
        Test.stopTest();
        Assert.areEqual(1, mock.captures, 'the money is really taken');
        Assert.areEqual('paid', l.status);
        Assert.areEqual('pay_ORD1', l.paymentId);
    }

    // ---------- the "pay first" rule ----------
    @IsTest
    static void withPaymentsOnAPricedEventCannotBeBookedWithoutPaying() {
        PaymentService.testConfig = paymentsOn();
        RegistrationHandler.CandidateInput i = formFor('Priced Event', 'sneaky@pay.test', 1);
        try {
            RegistrationHandler.registerCandidate(i);
            Assert.fail('payment is required');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('pay'), e.getMessage());
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'sneaky@pay.test']);
    }

    @IsTest
    static void withPaymentsOnAFreeEventIsStillBookedDirectly() {
        PaymentService.testConfig = paymentsOn();
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(formFor('Free Event', 'free@pay.test', 1));
        Assert.areEqual('BOOKED', r.outcome);
    }

    @IsTest
    static void withPaymentsOffEverythingBooksAsBefore() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(formFor('Priced Event', 'old@pay.test', 1));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(49.50, r.totalPrice);
        Assert.isNull([SELECT Payment_Status__c FROM Opportunity WHERE Id = :r.opportunityId].Payment_Status__c, 'not paid online');
    }

    // ---------- webhook signature and small helpers ----------
    @IsTest
    static void webhookSignatureMustMatchTheBodyAndSecret() {
        String body = '{"event":"payment_link.paid"}';
        String good = EncodingUtil.convertToHex(Crypto.generateMac('HmacSHA256', Blob.valueOf(body), Blob.valueOf('whsec_test')));
        Assert.isTrue(RazorpayClient.isWebhookSignatureValid(body, good, 'whsec_test'));
        Assert.isTrue(RazorpayClient.isWebhookSignatureValid(body, good.toUpperCase(), 'whsec_test'), 'hex case does not matter');
        Assert.isFalse(RazorpayClient.isWebhookSignatureValid(body + ' ', good, 'whsec_test'), 'a changed body');
        Assert.isFalse(RazorpayClient.isWebhookSignatureValid(body, good, 'other_secret'), 'a different secret');
        Assert.isFalse(RazorpayClient.isWebhookSignatureValid(body, null, 'whsec_test'));
        Assert.isFalse(RazorpayClient.isWebhookSignatureValid(body, good, null));
        Assert.isFalse(RazorpayClient.isWebhookSignatureValid(body, 'abc', 'whsec_test'));
    }

    @IsTest
    static void rupeesBecomePaiseExactly() {
        Assert.areEqual(4950, RazorpayClient.toPaise(49.50));
        Assert.areEqual(1999, RazorpayClient.toPaise(19.99));
        Assert.areEqual(199900, RazorpayClient.toPaise(1999));
    }

    @IsTest
    static void paymentIsRequiredOnlyWhenOnAndPriced() {
        Assert.isFalse(PaymentService.paymentRequired(eventId('Priced Event')), 'off');
        PaymentService.testConfig = paymentsOn();
        Assert.isTrue(PaymentService.paymentRequired(eventId('Priced Event')));
        Assert.isFalse(PaymentService.paymentRequired(eventId('Free Event')));
        Assert.isFalse(PaymentService.paymentRequired(eventId('No Price Event')));
        Assert.isFalse(PaymentService.paymentRequired(null));
    }
}
