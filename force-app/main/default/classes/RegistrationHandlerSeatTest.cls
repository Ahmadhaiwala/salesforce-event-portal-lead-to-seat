// Seats are only a number: Max Seats on the event (a Product2), Remaining Seats going down as people book.
// A booking is an Opportunity; Seat_Count__c says how many seats it holds.
@IsTest
private class RegistrationHandlerSeatTest {

    @TestSetup
    static void setup() {
        insert new List<Product2>{
            new Product2(Name = 'Counted Open', IsActive = true, Max_Seats__c = 8, Start_Date__c = Datetime.now().addDays(10), Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Counted VIP', IsActive = true, Max_Seats__c = 8, Start_Date__c = Datetime.now().addDays(11), Status__c = 'Open', Allow_Special_Requests__c = true)
        };
    }

    private static Product2 ev(String name) {
        return [SELECT Id, Max_Seats__c, Remaining_Seats__c FROM Product2 WHERE Name = :name];
    }

    private static RegistrationHandler.CandidateInput input(String email, Id eventId, Integer seats) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Sam';
        i.lastName = 'Seat';
        i.email = email;
        i.eventId = eventId;
        i.seatCount = seats;
        return i;
    }

    private static void setRemaining(String name, Integer left) {
        Product2 e = ev(name);
        e.Remaining_Seats__c = left;
        update e;
    }

    private static Integer bookings(Id eventId) {
        return [SELECT COUNT() FROM Opportunity WHERE Event__c = :eventId AND Registration_Status__c IN ('Confirmed', 'Pending Approval')];
    }

    @IsTest
    static void newEventStartsWithAllSeatsFree() {
        Product2 e = ev('Counted Open');
        Assert.areEqual(8, e.Max_Seats__c);
        Assert.areEqual(8, e.Remaining_Seats__c);
    }

    @IsTest
    static void bookingTwoSeatsTakesTwoOffTheEvent() {
        Product2 e = ev('Counted Open');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('two@seat.test', e.Id, 2));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(2, r.seatCount);
        Assert.isNotNull(r.registrationName, 'the ticket reference comes from the opportunity');
        Assert.areEqual(6, ev('Counted Open').Remaining_Seats__c);
        Opportunity o = [SELECT Seat_Count__c, Registration_Status__c, StageName, Attendee__c FROM Opportunity WHERE Event__c = :e.Id];
        Assert.areEqual(2, o.Seat_Count__c);
        Assert.areEqual('Confirmed', o.Registration_Status__c);
        Assert.areEqual('Closed Won', o.StageName);
        Assert.areEqual(r.contactId, o.Attendee__c);
    }

    @IsTest
    static void aBlankSeatCountMeansOneSeat() {
        Product2 e = ev('Counted Open');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('blank@seat.test', e.Id, null));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(1, r.seatCount);
        Assert.areEqual(7, ev('Counted Open').Remaining_Seats__c);
    }

    @IsTest
    static void atMostFiveSeatsPerTicket() {
        Product2 e = ev('Counted Open');
        for (Integer bad : new List<Integer>{ 6, 0, -1 }) {
            try {
                RegistrationHandler.registerCandidate(input('bad' + bad + '@seat.test', e.Id, bad));
                Assert.fail(bad + ' seats should be refused');
            } catch (AuraHandledException ex) {
                Assert.isTrue(ex.getMessage().contains('between 1 and 5'), ex.getMessage());
            }
        }
        Assert.areEqual(0, bookings(e.Id), 'nothing was booked');
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(input('five@seat.test', e.Id, 5)).outcome);
        Assert.areEqual(3, ev('Counted Open').Remaining_Seats__c);
    }

    @IsTest
    static void cannotBookMoreThanAreLeft() {
        setRemaining('Counted Open', 2);
        Product2 e = ev('Counted Open');
        try {
            RegistrationHandler.registerCandidate(input('toomany@seat.test', e.Id, 3));
            Assert.fail('3 seats should not fit when 2 are left');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('Only 2 seats are left'), ex.getMessage());
        }
        Assert.areEqual(0, bookings(e.Id));
        Assert.areEqual(2, ev('Counted Open').Remaining_Seats__c, 'the refused booking took nothing');
    }

    @IsTest
    static void theLastSeatsCannotBeSoldTwice() {
        Product2 e = ev('Counted Open');
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(input('a@seat.test', e.Id, 5)).outcome);
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(input('b@seat.test', e.Id, 3)).outcome);
        Assert.areEqual(0, ev('Counted Open').Remaining_Seats__c);
        // now full and no special requests: the next person only joins the interest list
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('c@seat.test', e.Id, 1));
        Assert.areEqual('FULL', r.outcome);
        Assert.areEqual(0, ev('Counted Open').Remaining_Seats__c);
        Assert.areEqual(2, bookings(e.Id));
    }

    @IsTest
    static void fullEventWithSpecialRequestsStoresACountAndTakesNothing() {
        setRemaining('Counted VIP', 0);
        Product2 e = ev('Counted VIP');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('vip@seat.test', e.Id, 3));
        Assert.areEqual('PENDING', r.outcome);
        Opportunity o = [SELECT Seat_Count__c, Registration_Status__c, StageName FROM Opportunity WHERE Event__c = :e.Id];
        Assert.areEqual(3, o.Seat_Count__c);
        Assert.areEqual('Pending Approval', o.Registration_Status__c);
        Assert.areEqual('Pending Special Approval', o.StageName);
        Assert.areEqual(0, ev('Counted VIP').Remaining_Seats__c, 'seats are only taken when it is approved');
    }

    @IsTest
    static void remainingSeatsAlwaysMatchTheSeatsBooked() {
        Product2 e = ev('Counted Open');
        RegistrationHandler.registerCandidate(input('c1@seat.test', e.Id, 3));
        RegistrationHandler.registerCandidate(input('c2@seat.test', e.Id, 2));
        Product2 after = ev('Counted Open');
        Decimal booked = 0;
        for (Opportunity o : [SELECT Seat_Count__c FROM Opportunity WHERE Event__c = :e.Id AND Registration_Status__c = 'Confirmed']) {
            booked += o.Seat_Count__c;
        }
        Assert.areEqual(5, booked);
        Assert.areEqual(after.Max_Seats__c - booked, after.Remaining_Seats__c);
    }

    @IsTest
    static void bookingTheSameEventTwiceIsRefused() {
        Product2 e = ev('Counted Open');
        RegistrationHandler.registerCandidate(input('dup@seat.test', e.Id, 1));
        RegistrationHandler.RegistrationResult second = RegistrationHandler.registerCandidate(input('dup@seat.test', e.Id, 1));
        Assert.areEqual('ALREADY', second.outcome);
        Assert.areEqual(7, ev('Counted Open').Remaining_Seats__c, 'the second attempt took nothing');
        Assert.areEqual(1, bookings(e.Id));
    }
}
