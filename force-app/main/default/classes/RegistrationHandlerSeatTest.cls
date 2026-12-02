// Seats are only a number: Max Seats on the venue/event, Remaining Seats going down as people book.
@IsTest
private class RegistrationHandlerSeatTest {

    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Seat Test Hall', Max_Seats__c = 8);
        insert v;
        insert new List<Event__c>{
            new Event__c(Name = 'Counted Open', Venue__c = v.Id, Start_Date__c = Datetime.now().addDays(10), Status__c = 'Open', Allow_Special_Requests__c = false),
            new Event__c(Name = 'Counted VIP', Venue__c = v.Id, Start_Date__c = Datetime.now().addDays(11), Status__c = 'Open', Allow_Special_Requests__c = true),
            new Event__c(Name = 'No Venue', Max_Seats__c = 10, Start_Date__c = Datetime.now().addDays(12), Status__c = 'Open', Allow_Special_Requests__c = false)
        };
    }

    private static Event__c ev(String name) {
        return [SELECT Id, Max_Seats__c, Remaining_Seats__c FROM Event__c WHERE Name = :name];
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
        Event__c e = ev(name);
        e.Remaining_Seats__c = left;
        update e;
    }

    @IsTest
    static void maxSeatsComeFromTheVenue() {
        Event__c e = ev('Counted Open');
        Assert.areEqual(8, e.Max_Seats__c);
        Assert.areEqual(8, e.Remaining_Seats__c);
    }

    @IsTest
    static void eventWithoutAVenueKeepsItsTypedMaxSeats() {
        Event__c e = ev('No Venue');
        Assert.areEqual(10, e.Max_Seats__c);
        Assert.areEqual(10, e.Remaining_Seats__c);
    }

    @IsTest
    static void bookingTwoSeatsTakesTwoOffTheEvent() {
        Event__c e = ev('Counted Open');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('two@seat.test', e.Id, 2));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(2, r.seatCount);
        Assert.areEqual(6, ev('Counted Open').Remaining_Seats__c);
        Assert.areEqual(2, [SELECT Seat_Count__c FROM Registration__c WHERE Event__c = :e.Id].Seat_Count__c);
    }

    @IsTest
    static void aBlankSeatCountMeansOneSeat() {
        Event__c e = ev('Counted Open');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('blank@seat.test', e.Id, null));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(1, r.seatCount);
        Assert.areEqual(7, ev('Counted Open').Remaining_Seats__c);
    }

    @IsTest
    static void aVenuelessEventWorksTheSameWay() {
        Event__c e = ev('No Venue');
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(input('nv@seat.test', e.Id, 3)).outcome);
        Assert.areEqual(7, ev('No Venue').Remaining_Seats__c);
    }

    @IsTest
    static void atMostFiveSeatsPerTicket() {
        Event__c e = ev('Counted Open');
        for (Integer bad : new List<Integer>{ 6, 0, -1 }) {
            try {
                RegistrationHandler.registerCandidate(input('bad' + bad + '@seat.test', e.Id, bad));
                Assert.fail(bad + ' seats should be refused');
            } catch (AuraHandledException ex) {
                Assert.isTrue(ex.getMessage().contains('between 1 and 5'), ex.getMessage());
            }
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Registration__c WHERE Event__c = :e.Id], 'nothing was booked');
        // five is fine
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(input('five@seat.test', e.Id, 5)).outcome);
        Assert.areEqual(3, ev('Counted Open').Remaining_Seats__c);
    }

    @IsTest
    static void cannotBookMoreThanAreLeft() {
        setRemaining('Counted Open', 2);
        Event__c e = ev('Counted Open');
        try {
            RegistrationHandler.registerCandidate(input('toomany@seat.test', e.Id, 3));
            Assert.fail('3 seats should not fit when 2 are left');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('Only 2 seats are left'), ex.getMessage());
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Registration__c WHERE Event__c = :e.Id]);
        Assert.areEqual(2, ev('Counted Open').Remaining_Seats__c, 'the refused booking took nothing');
    }

    @IsTest
    static void theLastSeatsCannotBeSoldTwice() {
        Event__c e = ev('Counted Open');
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(input('a@seat.test', e.Id, 5)).outcome);
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(input('b@seat.test', e.Id, 3)).outcome);
        Assert.areEqual(0, ev('Counted Open').Remaining_Seats__c);
        // now full and no special requests: the next person only joins the interest list
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('c@seat.test', e.Id, 1));
        Assert.areEqual('FULL', r.outcome);
        Assert.areEqual(0, ev('Counted Open').Remaining_Seats__c);
        Assert.areEqual(2, [SELECT COUNT() FROM Registration__c WHERE Event__c = :e.Id]);
    }

    @IsTest
    static void fullEventWithSpecialRequestsStoresACountAndTakesNothing() {
        setRemaining('Counted VIP', 0);
        Event__c e = ev('Counted VIP');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('vip@seat.test', e.Id, 3));
        Assert.areEqual('PENDING', r.outcome);
        Registration__c reg = [SELECT Seat_Count__c, Status__c FROM Registration__c WHERE Event__c = :e.Id];
        Assert.areEqual(3, reg.Seat_Count__c);
        Assert.areEqual('Pending Approval', reg.Status__c);
        Assert.areEqual(0, ev('Counted VIP').Remaining_Seats__c, 'seats are only taken when it is approved');
    }

    @IsTest
    static void remainingSeatsAlwaysMatchTheSeatsBooked() {
        Event__c e = ev('Counted Open');
        RegistrationHandler.registerCandidate(input('c1@seat.test', e.Id, 3));
        RegistrationHandler.registerCandidate(input('c2@seat.test', e.Id, 2));
        Event__c after = ev('Counted Open');
        Decimal booked = 0;
        for (Registration__c r : [SELECT Seat_Count__c FROM Registration__c WHERE Event__c = :e.Id]) {
            booked += r.Seat_Count__c;
        }
        Assert.areEqual(5, booked);
        Assert.areEqual(after.Max_Seats__c - booked, after.Remaining_Seats__c);
    }
}
