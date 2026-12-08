/**
 * Tests for "My tickets": an email shows its own bookings with their status, seats and payment.
 */
@IsTest
private class TicketLookupTest {

    @TestSetup
    static void setup() {
        Product2 ev = new Product2(Name = 'Lookup Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10),
            Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false);
        insert ev;
        Contact c = new Contact(FirstName = 'Mia', LastName = 'Lookup', Email = 'mia@look.test');
        Contact other = new Contact(FirstName = 'Ned', LastName = 'Other', Email = 'ned@look.test');
        insert new List<Contact>{ c, other };
        insert new List<Opportunity>{
            new Opportunity(Name = 'Mia booking', StageName = 'Closed Won', CloseDate = Date.today().addDays(10), Event__c = ev.Id,
                Attendee__c = c.Id, Seat_Count__c = 2, Amount = 99, Registration_Status__c = 'Confirmed', Payment_Status__c = 'Paid'),
            new Opportunity(Name = 'Ned booking', StageName = 'Closed Won', CloseDate = Date.today().addDays(10), Event__c = ev.Id,
                Attendee__c = other.Id, Seat_Count__c = 1, Registration_Status__c = 'Pending Approval', Payment_Status__c = 'Unpaid'),
            new Opportunity(Name = 'Mia abandoned', StageName = 'Closed Lost', CloseDate = Date.today(), Event__c = ev.Id,
                Attendee__c = c.Id, Seat_Count__c = 1, Registration_Status__c = 'Abandoned', Payment_Status__c = 'Unpaid')
        };
    }

    @IsTest
    static void anEmailShowsItsBookingsNewestFirstWithoutAbandonedOnes() {
        List<TicketLookup.Ticket> found = TicketLookup.findByEmail(' MIA@look.test ', null);
        Assert.areEqual(1, found.size(), 'the abandoned payment is not a booking');
        TicketLookup.Ticket t = found[0];
        Assert.areEqual('Lookup Event', t.eventName);
        Assert.areEqual('Open', t.eventStatus);
        Assert.isNull(t.venue, 'the event has no venue');
        Assert.areEqual(2, t.seats);
        Assert.areEqual('Confirmed', t.status);
        Assert.areEqual('Paid', t.paymentStatus);
        Assert.areEqual(99, t.amount);
        Assert.areEqual('Mia Lookup', t.attendeeName);
        Assert.isNotNull(t.ref);
    }

    @IsTest
    static void anEmailShowsOnlyItsOwnBookings() {
        List<TicketLookup.Ticket> found = TicketLookup.findByEmail('ned@look.test', null);
        Assert.areEqual(1, found.size());
        Assert.areEqual('Pending Approval', found[0].status);
    }

    @IsTest
    static void onlyAnApprovedUnpaidBookingWithAPriceIsPayableAndOnlyWithPaymentsOn() {
        Id nedId = [SELECT Id FROM Opportunity WHERE Name = 'Ned booking'].Id;
        update new Opportunity(Id = nedId, Registration_Status__c = 'Approved', Amount = 50);

        Assert.isFalse(TicketLookup.findByEmail('ned@look.test', null)[0].payable, 'payments are off');

        PaymentService.Config cfg = new PaymentService.Config();
        cfg.enabled = true;
        PaymentService.testConfig = cfg;
        Assert.isTrue(TicketLookup.findByEmail('ned@look.test', null)[0].payable, 'approved, unpaid, with a price');
        Assert.isFalse(TicketLookup.findByEmail('mia@look.test', null)[0].payable, 'already paid');

        update new Opportunity(Id = nedId, Registration_Status__c = 'Pending Approval');
        Assert.isFalse(TicketLookup.findByEmail('ned@look.test', null)[0].payable, 'not approved yet');
    }

    @IsTest
    static void anUnknownOrBlankEmailShowsNothing() {
        Assert.isTrue(TicketLookup.findByEmail('nobody@look.test', null).isEmpty());
        Assert.isTrue(TicketLookup.findByEmail('  ', null).isEmpty());
        Assert.isTrue(TicketLookup.findByEmail(null, null).isEmpty());
    }

    @IsTest
    static void theVisitPassIsRequiredWhenTheSecurityCheckIsOn() {
        TurnstileVerifier.Config t = new TurnstileVerifier.Config();
        t.enabled = true;
        t.secret = 'secret';
        TurnstileVerifier.testConfig = t;
        try {
            TicketLookup.findByEmail('mia@look.test', 'not-a-pass');
            Assert.fail('a lookup without a genuine pass is refused');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('security check'), e.getMessage());
        }
    }
}
