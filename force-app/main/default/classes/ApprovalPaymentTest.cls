/**
 * Tests for payment after approval: what happens to an approved special request on a priced event (asked to pay, then
 * booked), on a free event or with payments off (Closed Won as before), a payment that arrives, a link that runs out,
 * and a payment that arrives too late. Razorpay is mocked. Data is made in @TestSetup because a callout cannot
 * follow a save in the same transaction.
 */
@IsTest
private class ApprovalPaymentTest {

    private class RzpMock implements HttpCalloutMock {
        public String linkStatus = 'created';
        public Integer created = 0;
        public HttpRequest lastCreate;

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            String url = req.getEndpoint();
            res.setStatusCode(200);
            if (req.getMethod() == 'POST' && url.endsWith('/payment_links')) {
                lastCreate = req;
                created++;
                res.setBody('{"id":"plink_APPROVAL' + created + '","short_url":"https://rzp.io/i/approval' + created + '","status":"created"}');
            } else if (req.getMethod() == 'POST' && url.endsWith('/orders')) {
                created++;
                res.setBody('{"id":"order_TICKET' + created + '","status":"created"}');
            } else if (req.getMethod() == 'GET' && url.endsWith('/payments')) {
                res.setBody('{"items":[]}');
            } else if (req.getMethod() == 'GET' && url.contains('/orders/')) {
                res.setBody('{"id":"order_TICKET1","amount":20000,"status":"attempted"}');
            } else if (req.getMethod() == 'GET' && url.contains('/payment_links/')) {
                String id = url.substring(url.lastIndexOf('/') + 1);
                res.setBody('{"id":"' + id + '","status":"' + linkStatus + '"}');
            } else if (req.getMethod() == 'POST' && url.endsWith('/refund')) {
                res.setBody('{"id":"rfnd_TEST1","status":"processed"}');
            } else {
                res.setStatusCode(404);
                res.setBody('{"error":{"description":"Not mocked"}}');
            }
            return res;
        }
    }

    private static PaymentService.Config paymentsOn() {
        PaymentService.Config c = new PaymentService.Config();
        c.enabled = true;
        c.keyId = 'rzp_test_key';
        c.keySecret = 'test_secret';
        c.returnUrl = 'https://site.example.com/';
        c.webhookSecret = 'whsec_test';
        return c;
    }

    @TestSetup
    static void setup() {
        Pricebook2 book = new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true);
        insert book;
        List<Product2> events = new List<Product2>{
            new Product2(Name = 'Approval Paid Event', IsActive = true, Start_Date__c = Datetime.now().addDays(20), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = true),
            new Product2(Name = 'Approval Free Event', IsActive = true, Start_Date__c = Datetime.now().addDays(20), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = true)
        };
        insert events;
        Map<String, Decimal> prices = new Map<String, Decimal>{ 'Approval Paid Event' => 100, 'Approval Free Event' => 0 };
        List<PricebookEntry> standard = new List<PricebookEntry>();
        List<PricebookEntry> custom = new List<PricebookEntry>();
        for (Product2 ev : events) {
            standard.add(new PricebookEntry(Pricebook2Id = Test.getStandardPricebookId(), Product2Id = ev.Id, UnitPrice = prices.get(ev.Name), IsActive = true));
            custom.add(new PricebookEntry(Pricebook2Id = book.Id, Product2Id = ev.Id, UnitPrice = prices.get(ev.Name), IsActive = true));
        }
        insert standard;
        insert custom;

        Id paidId = [SELECT Id FROM Product2 WHERE Name = 'Approval Paid Event'].Id;
        Id freeId = [SELECT Id FROM Product2 WHERE Name = 'Approval Free Event'].Id;
        Account acct = new Account(Name = 'Approval Co');
        insert acct;
        List<Contact> people = new List<Contact>();
        for (String n : new List<String>{ 'Ask', 'Free', 'Settle', 'Expire', 'Late' }) {
            people.add(new Contact(FirstName = n, LastName = 'Person', Email = n.toLowerCase() + '@approval.test', AccountId = acct.Id));
        }
        insert people;

        // approved requests: Ask (right after approval), Free, Settle and Expire (waiting for payment), Late (already given up)
        List<Opportunity> bookings = new List<Opportunity>{
            booking('Ask', people[0], paidId, 2, 'Closed Won', 'Approved', null),
            booking('Free', people[1], freeId, 1, 'Closed Won', 'Approved', null),
            booking('Settle', people[2], paidId, 2, 'Quote Sent', 'Approved', 'Unpaid'),
            booking('Expire', people[3], paidId, 3, 'Quote Sent', 'Approved', 'Unpaid'),
            booking('Late', people[4], paidId, 1, 'Closed Lost', 'Abandoned', 'Unpaid')
        };
        insert bookings;
        EventPricing.priceBookings([SELECT Id, Name, Event__c, Seat_Count__c, Attendee__c, CloseDate FROM Opportunity WHERE Event__c = :paidId]);
        // the seats of the approved bookings (2 + 3 + 2) are taken
        update new Product2(Id = paidId, Remaining_Seats__c = 3);

        insert new List<Payment__c>{
            payment('plink_SETTLE', paidId, [SELECT Id FROM Opportunity WHERE Name = 'Settle booking'].Id, 2, 'settle@approval.test'),
            payment('plink_EXPIRE', paidId, [SELECT Id FROM Opportunity WHERE Name = 'Expire booking'].Id, 3, 'expire@approval.test'),
            payment('plink_LATE', paidId, [SELECT Id FROM Opportunity WHERE Name = 'Late booking'].Id, 1, 'late@approval.test'),
            // an order opened from My tickets for the Expire booking and never finished (45 minutes ago)
            payment('order_OLD1', paidId, [SELECT Id FROM Opportunity WHERE Name = 'Expire booking'].Id, 3, 'expire@approval.test')
        };
        Test.setCreatedDate([SELECT Id FROM Payment__c WHERE Razorpay_Link_Id__c = 'order_OLD1'].Id, Datetime.now().addMinutes(-45));
    }

    private static Opportunity booking(String who, Contact c, Id eventId, Integer seats, String stage, String status, String paymentStatus) {
        return new Opportunity(Name = who + ' booking', AccountId = c.AccountId, Attendee__c = c.Id, CloseDate = Date.today().addDays(20),
            StageName = stage, Event__c = eventId, Seat_Count__c = seats, Registration_Status__c = status, Payment_Status__c = paymentStatus);
    }

    private static Payment__c payment(String linkId, Id eventId, Id bookingId, Integer seats, String email) {
        return new Payment__c(Status__c = 'Created', Event__c = eventId, Opportunity__c = bookingId, Seat_Count__c = seats, Email__c = email,
            Amount__c = 100 * seats, Reference__c = 'REF' + linkId, Razorpay_Link_Id__c = linkId, Pay_Url__c = 'https://rzp.io/i/' + linkId);
    }

    private static Id bookingId(String who) {
        String name = who + ' booking';
        return [SELECT Id FROM Opportunity WHERE Name = :name].Id;
    }

    // ---------- the approver said yes ----------
    @IsTest
    static void anApprovedRequestWithAPriceIsAskedToPayWhenPaymentsAreOn() {
        PaymentService.testConfig = paymentsOn();
        RzpMock mock = new RzpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Id id = bookingId('Ask');
        Decimal amount = [SELECT Amount FROM Opportunity WHERE Id = :id].Amount;
        Assert.areEqual(200, amount, '2 seats x 100');

        Test.startTest();
        List<ApprovalPayment.Result> r = ApprovalPayment.afterApproval(new List<Id>{ id });
        Test.stopTest();

        Assert.isTrue(r[0].needsPayment);
        Opportunity o = [SELECT StageName, Payment_Status__c, Registration_Status__c FROM Opportunity WHERE Id = :id];
        Assert.areEqual('Quote Sent', o.StageName, 'waiting for the money, not Closed Won');
        Assert.areEqual('Unpaid', o.Payment_Status__c);
        Assert.areEqual('Approved', o.Registration_Status__c, 'the seats stay reserved');
        Payment__c p = [SELECT Status__c, Amount__c, Seat_Count__c, Pay_Url__c, Email__c, Razorpay_Link_Id__c FROM Payment__c WHERE Opportunity__c = :id];
        Assert.areEqual('Created', p.Status__c);
        Assert.areEqual(200, p.Amount__c);
        Assert.areEqual(2, p.Seat_Count__c);
        Assert.areEqual('ask@approval.test', p.Email__c);
        Assert.isNotNull(p.Pay_Url__c);
        Assert.areEqual(1, mock.created, 'one payment link');
        Assert.areEqual(0, [SELECT COUNT() FROM Order WHERE OpportunityId = :id], 'no ticket until it is paid');
    }

    @IsTest
    static void withPaymentsOffAnApprovedRequestIsClosedWonAsBefore() {
        Id id = bookingId('Ask');
        List<ApprovalPayment.Result> r = ApprovalPayment.afterApproval(new List<Id>{ id });
        Assert.isFalse(r[0].needsPayment);
        Assert.areEqual('Closed Won', [SELECT StageName FROM Opportunity WHERE Id = :id].StageName);
        Assert.areEqual(0, [SELECT COUNT() FROM Payment__c WHERE Opportunity__c = :id]);
    }

    @IsTest
    static void aFreeEventNeedsNoPayment() {
        PaymentService.testConfig = paymentsOn();
        Id id = bookingId('Free');
        List<ApprovalPayment.Result> r = ApprovalPayment.afterApproval(new List<Id>{ id });
        Assert.isFalse(r[0].needsPayment);
        Assert.areEqual('Closed Won', [SELECT StageName FROM Opportunity WHERE Id = :id].StageName);
    }

    @IsTest
    static void theLinkLastsThreeDaysButNeverPastTheEvent() {
        Assert.areEqual(72 * 60, ApprovalPayment.linkMinutes(Datetime.now().addDays(20)));
        Integer soon = ApprovalPayment.linkMinutes(Datetime.now().addHours(5));
        Assert.isTrue(soon >= 295 && soon <= 300, 'about 5 hours: ' + soon);
        Assert.areEqual(30, ApprovalPayment.linkMinutes(Datetime.now().addMinutes(5)), 'never shorter than 30 minutes');
    }

    // ---------- the payment arrives ----------
    @IsTest
    static void payingBooksTheApprovedRequestAndIssuesTheTicket() {
        Id id = bookingId('Settle');
        Integer opportunities = [SELECT COUNT() FROM Opportunity];

        RegistrationHandler.RegistrationResult r = PaymentService.markPaid('plink_SETTLE', 'pay_SETTLE1');

        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(id, r.opportunityId, 'the existing booking, not a new one');
        Assert.areEqual(opportunities, [SELECT COUNT() FROM Opportunity], 'no second booking is made');
        Opportunity o = [SELECT StageName, Payment_Status__c, Registration_Status__c FROM Opportunity WHERE Id = :id];
        Assert.areEqual('Closed Won - Paid', o.StageName);
        Assert.areEqual('Paid', o.Payment_Status__c);
        Assert.areEqual('Approved', o.Registration_Status__c);
        Assert.areEqual('Accepted', [SELECT Status FROM Quote WHERE OpportunityId = :id].Status);
        List<Order> orders = [SELECT Status, TotalAmount FROM Order WHERE OpportunityId = :id];
        Assert.areEqual(1, orders.size(), 'the ticket');
        Assert.areEqual('Activated', orders[0].Status);
        Assert.areEqual(200, orders[0].TotalAmount);
        Payment__c p = [SELECT Status__c, Opportunity__c, Razorpay_Payment_Id__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_SETTLE'];
        Assert.areEqual('Booked', p.Status__c);
        Assert.areEqual(id, p.Opportunity__c);
        Assert.areEqual('pay_SETTLE1', p.Razorpay_Payment_Id__c);
    }

    @IsTest
    static void payingTwiceDoesNothingTheSecondTime() {
        PaymentService.markPaid('plink_SETTLE', 'pay_SETTLE1');
        RegistrationHandler.RegistrationResult again = PaymentService.markPaid('plink_SETTLE', 'pay_SETTLE1');
        Assert.areEqual('BOOKED', again.outcome);
        Assert.areEqual(1, [SELECT COUNT() FROM Order WHERE OpportunityId = :bookingId('Settle')]);
    }

    // ---------- the link runs out ----------
    @IsTest
    static void anUnpaidLinkClosesTheBookingAndGivesTheSeatsBack() {
        PaymentService.testConfig = paymentsOn();
        RzpMock mock = new RzpMock();
        mock.linkStatus = 'expired';
        Test.setMock(HttpCalloutMock.class, mock);
        Id id = bookingId('Expire');
        Id eventId = [SELECT Event__c FROM Opportunity WHERE Id = :id].Event__c;
        Decimal seatsBefore = [SELECT Remaining_Seats__c FROM Product2 WHERE Id = :eventId].Remaining_Seats__c;
        Integer opportunities = [SELECT COUNT() FROM Opportunity];

        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.complete('plink_EXPIRE');
        Test.stopTest();

        Assert.areEqual('NOT_PAID', r.outcome);
        Opportunity o = [SELECT StageName, Registration_Status__c, Loss_Reason__c, Payment_Status__c FROM Opportunity WHERE Id = :id];
        Assert.areEqual('Closed Lost', o.StageName);
        Assert.areEqual('Abandoned', o.Registration_Status__c);
        Assert.areEqual('Abandoned', o.Loss_Reason__c);
        Assert.areEqual('Unpaid', o.Payment_Status__c);
        Assert.areEqual(seatsBefore + 3, [SELECT Remaining_Seats__c FROM Product2 WHERE Id = :eventId].Remaining_Seats__c, 'its 3 seats went back');
        Assert.areEqual('Expired', [SELECT Status__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_EXPIRE'].Status__c);
        Assert.areEqual(opportunities, [SELECT COUNT() FROM Opportunity], 'no extra Abandoned booking is written');
    }

    @IsTest
    static void aStillOpenLinkChangesNothing() {
        PaymentService.testConfig = paymentsOn();
        RzpMock mock = new RzpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.complete('plink_EXPIRE');
        Test.stopTest();
        Assert.areEqual('PENDING_PAYMENT', r.outcome);
        Assert.areEqual('Quote Sent', [SELECT StageName FROM Opportunity WHERE Id = :bookingId('Expire')].StageName);
    }

    @IsTest
    static void payingAfterTheSeatsWereGivenBackIsRefunded() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Test.startTest();
        RegistrationHandler.RegistrationResult r = PaymentService.markPaid('plink_LATE', 'pay_LATE1');
        Test.stopTest();
        Assert.areEqual('REFUND', r.outcome);
        Payment__c p = [SELECT Status__c, Refund_Id__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_LATE'];
        Assert.areEqual('Refunded', p.Status__c);
        Assert.areEqual('rfnd_TEST1', p.Refund_Id__c);
        Assert.areEqual('Closed Lost', [SELECT StageName FROM Opportunity WHERE Id = :bookingId('Late')].StageName, 'the booking stays closed');
    }

    // ---------- paying from My tickets (an order for the approved booking, paid in the window on the page) ----------
    @IsTest
    static void anApprovedUnpaidBookingCanBePaidFromMyTickets() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Id id = bookingId('Settle');
        String ref = [SELECT Registration_Ref__c FROM Opportunity WHERE Id = :id].Registration_Ref__c;

        Test.startTest();
        PaymentService.PaymentStart s = PaymentService.createPaymentForBooking(' SETTLE@approval.test ', ref);
        Test.stopTest();

        Assert.areEqual('order_TICKET1', s.orderId);
        Assert.areEqual(20000, s.amountPaise, '2 seats x 100, worked out on the server');
        Assert.areEqual('rzp_test_key', s.keyId);
        Payment__c p = [SELECT Status__c, Opportunity__c, Amount__c, Request_JSON__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'order_TICKET1'];
        Assert.areEqual(id, p.Opportunity__c, 'tied to the existing booking');
        Assert.areEqual('Created', p.Status__c);
        Assert.areEqual(200, p.Amount__c);
        Assert.isNull(p.Request_JSON__c, 'no new booking is made from it');

        RegistrationHandler.RegistrationResult r = PaymentService.markPaid('order_TICKET1', 'pay_TICKET1');
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(id, r.opportunityId);
        Assert.areEqual('Paid', [SELECT Payment_Status__c FROM Opportunity WHERE Id = :id].Payment_Status__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Order WHERE OpportunityId = :id], 'the ticket is issued');
    }

    @IsTest
    static void onlyTheOwnersEmailCanStartThePayment() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        String ref = [SELECT Registration_Ref__c FROM Opportunity WHERE Id = :bookingId('Settle')].Registration_Ref__c;
        try {
            PaymentService.createPaymentForBooking('someone@else.test', ref);
            Assert.fail('another email may not pay for this ticket');
        } catch (PaymentService.PaymentException e) {
            Assert.isTrue(e.getMessage().contains('could not find'), e.getMessage());
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Payment__c WHERE Razorpay_Link_Id__c LIKE 'order_TICKET%']);
    }

    @IsTest
    static void thereIsNothingToPayOnAFreeOrClosedBooking() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        String free = [SELECT Registration_Ref__c FROM Opportunity WHERE Id = :bookingId('Free')].Registration_Ref__c;
        String late = [SELECT Registration_Ref__c FROM Opportunity WHERE Id = :bookingId('Late')].Registration_Ref__c;
        try {
            PaymentService.createPaymentForBooking('free@approval.test', free);
            Assert.fail('a free booking has nothing to pay');
        } catch (PaymentService.PaymentException e) {
            Assert.isTrue(e.getMessage().contains('nothing to pay'), e.getMessage());
        }
        try {
            PaymentService.createPaymentForBooking('late@approval.test', late);
            Assert.fail('an abandoned booking has nothing to pay');
        } catch (PaymentService.PaymentException e) {
            Assert.isTrue(e.getMessage().contains('nothing to pay'), e.getMessage());
        }
    }

    @IsTest
    static void aTicketAlreadyPaidCannotBePaidAgain() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Id id = bookingId('Settle');
        PaymentService.markPaid('plink_SETTLE', 'pay_SETTLE1');
        String ref = [SELECT Registration_Ref__c FROM Opportunity WHERE Id = :id].Registration_Ref__c;
        try {
            PaymentService.createPaymentForBooking('settle@approval.test', ref);
            Assert.fail('already paid');
        } catch (PaymentService.PaymentException e) {
            Assert.isTrue(e.getMessage().contains('already paid'), e.getMessage());
        }
    }

    @IsTest
    static void aSecondPaymentForAnAlreadyPaidBookingIsRefunded() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Id id = bookingId('Settle');
        String ref = [SELECT Registration_Ref__c FROM Opportunity WHERE Id = :id].Registration_Ref__c;
        Test.startTest();
        PaymentService.createPaymentForBooking('settle@approval.test', ref);   // the page's window is opened...
        PaymentService.markPaid('plink_SETTLE', 'pay_SETTLE1');               // ...but the emailed link was paid first
        RegistrationHandler.RegistrationResult r = PaymentService.markPaid('order_TICKET1', 'pay_TICKET1');
        Test.stopTest();
        Assert.areEqual('REFUND', r.outcome, 'the second payment is given back');
        Assert.areEqual(1, [SELECT COUNT() FROM Order WHERE OpportunityId = :id], 'still one ticket');
        Assert.areEqual('Refunded', [SELECT Status__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'order_TICKET1'].Status__c);
    }

    @IsTest
    static void anUnfinishedOrderDoesNotCloseTheBookingWhoseLinkIsStillGood() {
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Id id = bookingId('Expire');
        Id eventId = [SELECT Event__c FROM Opportunity WHERE Id = :id].Event__c;
        Decimal seatsBefore = [SELECT Remaining_Seats__c FROM Product2 WHERE Id = :eventId].Remaining_Seats__c;

        Test.startTest();
        PaymentService.complete('order_OLD1');
        Test.stopTest();

        Assert.areEqual('Expired', [SELECT Status__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'order_OLD1'].Status__c);
        Assert.areEqual('Created', [SELECT Status__c FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_EXPIRE'].Status__c, 'its emailed link is still open');
        Opportunity o = [SELECT Registration_Status__c, StageName FROM Opportunity WHERE Id = :id];
        Assert.areEqual('Approved', o.Registration_Status__c, 'the booking keeps waiting');
        Assert.areEqual('Quote Sent', o.StageName);
        Assert.areEqual(seatsBefore, [SELECT Remaining_Seats__c FROM Product2 WHERE Id = :eventId].Remaining_Seats__c, 'no seats given back');
    }

    // ---------- holds and the safety net ----------
    @IsTest
    static void aPaymentForAnApprovedBookingHoldsNoExtraSeats() {
        Id eventId = [SELECT Id FROM Product2 WHERE Name = 'Approval Paid Event'].Id;
        Assert.areEqual(0, PaymentService.heldSeats(eventId, 'someone@else.test'), 'its seats were taken when it was approved');
    }

    @IsTest
    static void theSafetyNetWatchesApprovalPaymentsForDays() {
        PaymentService.testConfig = paymentsOn();
        Payment__c p = [SELECT Id FROM Payment__c WHERE Razorpay_Link_Id__c = 'plink_SETTLE'];
        Test.setCreatedDate(p.Id, Datetime.now().addDays(-2));
        // the two day old link for an approved request is still checked, and so is the unfinished order from 45 minutes ago
        Assert.areEqual(2, PaymentReconciler.checkOpenPayments());
    }
}
