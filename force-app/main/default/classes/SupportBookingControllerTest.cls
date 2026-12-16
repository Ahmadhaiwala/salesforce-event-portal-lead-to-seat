/**
 * Tests for the Booking and payment panel on the Case page: what it shows, resending the ticket email, linking a
 * booking, and refunding (who may, what changes, never twice). Razorpay is mocked. Data is made in @TestSetup
 * because a callout cannot follow a save in the same transaction.
 */
@IsTest
private class SupportBookingControllerTest {

    private class RzpMock implements HttpCalloutMock {
        public Integer refunds = 0;
        public HttpRequest lastRefund;
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            if (req.getMethod() == 'POST' && req.getEndpoint().endsWith('/refund')) {
                refunds++;
                lastRefund = req;
                res.setStatusCode(200);
                res.setBody('{"id":"rfnd_SUP1","status":"processed"}');
            } else {
                res.setStatusCode(404);
                res.setBody('{"error":{"description":"Not mocked"}}');
            }
            return res;
        }
    }

    private class RefusingMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(400);
            res.setBody('{"error":{"description":"The payment has already been fully refunded"}}');
            return res;
        }
    }

    private static PaymentService.Config paymentsOn() {
        PaymentService.Config c = new PaymentService.Config();
        c.enabled = true;
        c.keyId = 'rzp_test_key';
        c.keySecret = 'test_secret';
        return c;
    }

    @TestSetup
    static void setup() {
        Product2 ev = new Product2(Name = 'Support Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10),
            Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false);
        insert ev;
        Account acct = new Account(Name = 'Support Co');
        insert acct;
        Contact person = new Contact(FirstName = 'Sam', LastName = 'Buyer', Email = 'sam@support.test', AccountId = acct.Id);
        insert person;
        Opportunity booking = new Opportunity(Name = 'Sam booking', AccountId = acct.Id, Attendee__c = person.Id,
            CloseDate = Date.today().addDays(10), StageName = 'Closed Won', Event__c = ev.Id, Seat_Count__c = 3,
            Registration_Status__c = 'Confirmed', Payment_Status__c = 'Paid', Amount = 300);
        insert booking;   // the booking flow takes its 3 seats off the event: 7 are left
        insert new Payment__c(Status__c = 'Booked', Event__c = ev.Id, Opportunity__c = booking.Id, Seat_Count__c = 3,
            Email__c = 'sam@support.test', Amount__c = 300, Reference__c = 'REFSUP1', Razorpay_Link_Id__c = 'order_SUP1',
            Razorpay_Payment_Id__c = 'pay_SUP1', Paid_On__c = Datetime.now().addHours(-1));
        insert new Case(Subject = 'Ticket email never came', Origin = 'Web', SuppliedEmail = 'sam@support.test',
            ContactId = person.Id, Booking__c = booking.Id);
        insert new Case(Subject = 'Which booking?', Origin = 'Web', SuppliedEmail = 'sam@support.test', Registration_Ref__c = 'TYPO-1');
    }

    private static Case linkedCase() {
        return [SELECT Id, Booking__c FROM Case WHERE Subject = 'Ticket email never came'];
    }

    // ---------- the panel ----------
    @IsTest
    static void theSummaryShowsTheBookingItsPaymentAndWhatCanBeSent() {
        SupportBookingController.testMayRefund = true;
        SupportBookingController.Summary s = SupportBookingController.getSummary(linkedCase().Id);
        Assert.isTrue(s.hasBooking);
        Assert.areEqual(3, s.seats);
        Assert.areEqual('sam@support.test', s.attendeeEmail);
        Assert.areEqual('Booking confirmation and ticket', s.resendLabel);
        Assert.areEqual(1, s.payments.size());
        Assert.isTrue(s.payments[0].canRefund);
        Assert.isTrue(s.mayRefund);
        Assert.isTrue(s.canCancelBooking, 'one payment holds the whole booking');
    }

    @IsTest
    static void aCaseWithNoBookingSaysSoAndKeepsWhatTheVisitorTyped() {
        Case c = [SELECT Id FROM Case WHERE Subject = 'Which booking?'];
        SupportBookingController.Summary s = SupportBookingController.getSummary(c.Id);
        Assert.isFalse(s.hasBooking);
        Assert.areEqual('TYPO-1', s.typedRef);
    }

    @IsTest
    static void anAgentCanLinkTheRightBooking() {
        Case c = [SELECT Id FROM Case WHERE Subject = 'Which booking?'];
        String ref = [SELECT Registration_Ref__c FROM Opportunity WHERE Name = 'Sam booking'].Registration_Ref__c;
        SupportBookingController.linkBooking(c.Id, ref);
        Assert.isNotNull([SELECT Booking__c FROM Case WHERE Id = :c.Id].Booking__c);
        Assert.areEqual(1, [SELECT COUNT() FROM CaseComment WHERE ParentId = :c.Id]);
        try {
            SupportBookingController.linkBooking(c.Id, 'NO-SUCH-REF');
            Assert.fail('expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('No booking'), e.getMessage());
        }
    }

    // ---------- resend ----------
    @IsTest
    static void resendingSendsToTheCorrectedAddressAndLogsItOnTheCase() {
        Case c = linkedCase();
        Test.startTest();
        String msg = SupportBookingController.resendTicket(c.Id, 'sam.right@support.test', false);
        Test.stopTest();
        Assert.isTrue(msg.contains('sam.right@support.test'), msg);
        List<EmailMessage> logged = [SELECT ToAddress, Subject, Incoming FROM EmailMessage WHERE ParentId = :c.Id];
        Assert.areEqual(1, logged.size());
        Assert.areEqual('sam.right@support.test', logged[0].ToAddress);
        Assert.areEqual(false, logged[0].Incoming);
    }

    @IsTest
    static void resendingNeedsAValidAddressAndAConfirmedBooking() {
        Case c = linkedCase();
        try {
            SupportBookingController.resendTicket(c.Id, 'not-an-email', false);
            Assert.fail('expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('valid email'), e.getMessage());
        }
        update new Opportunity(Id = c.Booking__c, Payment_Status__c = 'Refunded');
        SupportBookingController.Summary s = SupportBookingController.getSummary(c.Id);
        Assert.isNull(s.resendLabel, 'nothing is sent for a refunded booking');
        try {
            SupportBookingController.resendTicket(c.Id, 'sam@support.test', false);
            Assert.fail('expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('refunded'), e.getMessage());
        }
    }

    // ---------- refund ----------
    @IsTest
    static void aPaymentsAgentRefundsAndTheBookingIsCancelledWithItsSeatsReturned() {
        SupportBookingController.testMayRefund = true;
        PaymentService.testConfig = paymentsOn();
        RzpMock mock = new RzpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Case c = linkedCase();
        Id paymentId = [SELECT Id FROM Payment__c WHERE Razorpay_Payment_Id__c = 'pay_SUP1'].Id;

        Test.startTest();
        String msg = SupportBookingController.refund(c.Id, paymentId, 'Paid twice by mistake', true);
        Test.stopTest();

        Assert.isTrue(msg.contains('rfnd_SUP1'), msg);
        Assert.areEqual(1, mock.refunds);
        Assert.isTrue(mock.lastRefund.getEndpoint().contains('/payments/pay_SUP1/refund'));
        Assert.isTrue(mock.lastRefund.getBody().contains('"amount":30000'), 'the whole amount, in paise');
        Payment__c p = [SELECT Status__c, Refund_Id__c FROM Payment__c WHERE Id = :paymentId];
        Assert.areEqual('Refunded', p.Status__c);
        Assert.areEqual('rfnd_SUP1', p.Refund_Id__c);
        Opportunity o = [SELECT Payment_Status__c, Registration_Status__c FROM Opportunity WHERE Id = :c.Booking__c];
        Assert.areEqual('Refunded', o.Payment_Status__c);
        Assert.areEqual('Abandoned', o.Registration_Status__c, 'the booking no longer holds seats');
        Assert.areEqual(10, [SELECT Remaining_Seats__c FROM Product2 WHERE Name = 'Support Event'].Remaining_Seats__c, '7 + 3 seats back');
        CaseComment note = [SELECT CommentBody, IsPublished FROM CaseComment WHERE ParentId = :c.Id];
        Assert.isTrue(note.CommentBody.contains('Paid twice by mistake') && note.CommentBody.contains('rfnd_SUP1'), note.CommentBody);
        Assert.isFalse(note.IsPublished, 'the customer does not see it');
    }

    @IsTest
    static void aRefundCanLeaveTheBookingAndItsSeatsAlone() {
        SupportBookingController.testMayRefund = true;
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Case c = linkedCase();
        Id paymentId = [SELECT Id FROM Payment__c WHERE Razorpay_Payment_Id__c = 'pay_SUP1'].Id;
        Test.startTest();
        SupportBookingController.refund(c.Id, paymentId, 'Goodwill refund', false);
        Test.stopTest();
        Opportunity o = [SELECT Payment_Status__c, Registration_Status__c FROM Opportunity WHERE Id = :c.Booking__c];
        Assert.areEqual('Refunded', o.Payment_Status__c);
        Assert.areEqual('Confirmed', o.Registration_Status__c);
        Assert.areEqual(7, [SELECT Remaining_Seats__c FROM Product2 WHERE Name = 'Support Event'].Remaining_Seats__c);
    }

    @IsTest
    static void onlyPeopleWithThePermissionCanRefund() {
        SupportBookingController.testMayRefund = false;
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Case c = linkedCase();
        Id paymentId = [SELECT Id FROM Payment__c WHERE Razorpay_Payment_Id__c = 'pay_SUP1'].Id;
        try {
            SupportBookingController.refund(c.Id, paymentId, 'Because I want to', true);
            Assert.fail('expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Payments support'), e.getMessage());
        }
        Assert.areEqual('Booked', [SELECT Status__c FROM Payment__c WHERE Id = :paymentId].Status__c, 'nothing changed');
    }

    @IsTest
    static void aRefundNeedsAReasonAndHappensOnlyOnce() {
        SupportBookingController.testMayRefund = true;
        PaymentService.testConfig = paymentsOn();
        RzpMock mock = new RzpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Case c = linkedCase();
        Id paymentId = [SELECT Id FROM Payment__c WHERE Razorpay_Payment_Id__c = 'pay_SUP1'].Id;
        Test.startTest();
        try {
            SupportBookingController.refund(c.Id, paymentId, '  ', true);
            Assert.fail('expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('why'), e.getMessage());
        }
        SupportBookingController.refund(c.Id, paymentId, 'Customer was charged twice', false);
        try {
            SupportBookingController.refund(c.Id, paymentId, 'Customer was charged twice', false);
            Assert.fail('expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('already refunded'), e.getMessage());
        }
        Test.stopTest();
        Assert.areEqual(1, mock.refunds, 'Razorpay is asked once');
    }

    @IsTest
    static void aPaymentFromAnotherBookingCannotBeRefundedFromThisCase() {
        SupportBookingController.testMayRefund = true;
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());
        Case other = [SELECT Id FROM Case WHERE Subject = 'Which booking?'];
        Id paymentId = [SELECT Id FROM Payment__c WHERE Razorpay_Payment_Id__c = 'pay_SUP1'].Id;
        try {
            SupportBookingController.refund(other.Id, paymentId, 'Trying another booking', false);
            Assert.fail('expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e.getMessage());
        }
        Assert.areEqual('Booked', [SELECT Status__c FROM Payment__c WHERE Id = :paymentId].Status__c);
    }

    @IsTest
    static void whenRazorpayRefusesNothingIsChanged() {
        SupportBookingController.testMayRefund = true;
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RefusingMock());
        Case c = linkedCase();
        Id paymentId = [SELECT Id FROM Payment__c WHERE Razorpay_Payment_Id__c = 'pay_SUP1'].Id;
        try {
            SupportBookingController.refund(c.Id, paymentId, 'Customer asked for it', true);
            Assert.fail('expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Razorpay did not refund'), e.getMessage());
        }
        Assert.areEqual('Booked', [SELECT Status__c FROM Payment__c WHERE Id = :paymentId].Status__c);
        Assert.areEqual('Paid', [SELECT Payment_Status__c FROM Opportunity WHERE Id = :c.Booking__c].Payment_Status__c);
        Assert.areEqual(0, [SELECT COUNT() FROM CaseComment WHERE ParentId = :c.Id]);
    }
}
