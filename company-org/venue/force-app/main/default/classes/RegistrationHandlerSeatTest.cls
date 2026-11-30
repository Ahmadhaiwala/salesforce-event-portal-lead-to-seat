@IsTest
private class RegistrationHandlerSeatTest {

    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Seat Test Hall');
        insert v;
        insert new Venue_Section__c(Name = 'Gold', Venue__c = v.Id, Rows__c = 2, Seats_Per_Row__c = 4, Sort_Order__c = 1);
        insert new List<Event__c>{
            new Event__c(Name = 'Seated Open', Venue__c = v.Id, Start_Date__c = Datetime.now().addDays(10), Status__c = 'Open', Allow_Special_Requests__c = false),
            new Event__c(Name = 'Seated VIP', Venue__c = v.Id, Start_Date__c = Datetime.now().addDays(11), Status__c = 'Open', Allow_Special_Requests__c = true)
        };
    }

    private static Event__c ev(String name) {
        return [SELECT Id, Max_Seats__c, Remaining_Seats__c, Venue__c FROM Event__c WHERE Name = :name];
    }

    private static List<Seat__c> seats(Integer n) {
        return [SELECT Id, Name FROM Seat__c ORDER BY Name LIMIT :n];
    }

    private static List<Id> ids(List<Seat__c> seats) {
        List<Id> r = new List<Id>();
        for (Seat__c s : seats) {
            r.add(s.Id);
        }
        return r;
    }

    private static RegistrationHandler.CandidateInput input(String email, Id eventId) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Sam';
        i.lastName = 'Seat';
        i.email = email;
        i.eventId = eventId;
        return i;
    }

    private static void fillEvent(String name) {
        Event__c e = ev(name);
        e.Remaining_Seats__c = 0;
        update e;
    }

    @IsTest
    static void maxSeatsComeFromTheVenue() {
        Event__c e = ev('Seated Open');
        Assert.areEqual(8, e.Max_Seats__c);
        Assert.areEqual(8, e.Remaining_Seats__c);
    }

    @IsTest
    static void bookingTwoSeatsHoldsThemAndTakesTwoOffTheEvent() {
        Event__c e = ev('Seated Open');
        RegistrationHandler.CandidateInput i = input('two@seat.test', e.Id);
        i.seatIds = ids(seats(2));
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(i);
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(2, r.seatCount);
        Assert.areEqual(2, [SELECT COUNT() FROM Registration_Seat__c WHERE Event__c = :e.Id]);
        Assert.areEqual(6, ev('Seated Open').Remaining_Seats__c);
        Registration__c reg = [SELECT Seat_Count__c, Seat_Labels__c FROM Registration__c WHERE Event__c = :e.Id];
        Assert.areEqual(2, reg.Seat_Count__c);
        Assert.isTrue(reg.Seat_Labels__c.contains('A-1'));
    }

    @IsTest
    static void aTakenSeatCannotBeBookedAgain() {
        Event__c e = ev('Seated Open');
        List<Seat__c> two = seats(2);
        RegistrationHandler.CandidateInput first = input('first@seat.test', e.Id);
        first.seatIds = new List<Id>{ two[0].Id };
        RegistrationHandler.registerCandidate(first);

        RegistrationHandler.CandidateInput second = input('second@seat.test', e.Id);
        second.seatIds = new List<Id>{ two[0].Id, two[1].Id };
        try {
            RegistrationHandler.registerCandidate(second);
            Assert.fail('the taken seat should have been refused');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('taken'), ex.getMessage());
        }
        Assert.areEqual(1, [SELECT COUNT() FROM Registration_Seat__c WHERE Event__c = :e.Id], 'nothing from the failed booking is kept');
    }

    @IsTest
    static void atMostFiveSeatsPerTicket() {
        Event__c e = ev('Seated Open');
        RegistrationHandler.CandidateInput i = input('six@seat.test', e.Id);
        i.seatIds = ids(seats(6));
        try {
            RegistrationHandler.registerCandidate(i);
            Assert.fail('six seats should be refused');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('between 1 and 5'), ex.getMessage());
        }
        // five is fine
        RegistrationHandler.CandidateInput ok = input('five@seat.test', e.Id);
        ok.seatIds = ids(seats(5));
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(ok).outcome);
        Assert.areEqual(3, ev('Seated Open').Remaining_Seats__c);
    }

    @IsTest
    static void seatsAreRequiredWhenTheEventHasAVenue() {
        Event__c e = ev('Seated Open');
        try {
            RegistrationHandler.registerCandidate(input('none@seat.test', e.Id));
            Assert.fail('a booking with no seats should be refused');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('between 1 and 5'), ex.getMessage());
        }
    }

    @IsTest
    static void fullEventWithSpecialRequestsStoresACountAndNoSeats() {
        fillEvent('Seated VIP');
        Event__c e = ev('Seated VIP');
        RegistrationHandler.CandidateInput i = input('vip@seat.test', e.Id);
        i.seatCount = 3;
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(i);
        Assert.areEqual('PENDING', r.outcome);
        Registration__c reg = [SELECT Seat_Count__c, Status__c FROM Registration__c WHERE Event__c = :e.Id];
        Assert.areEqual(3, reg.Seat_Count__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Registration_Seat__c WHERE Event__c = :e.Id]);
    }

    @IsTest
    static void seatMapShowsTakenSeats() {
        Event__c e = ev('Seated Open');
        List<Seat__c> one = seats(1);
        RegistrationHandler.CandidateInput i = input('map@seat.test', e.Id);
        i.seatIds = new List<Id>{ one[0].Id };
        RegistrationHandler.registerCandidate(i);
        EventController.SeatMap seatMap = EventController.getSeatMap(e.Id);
        Assert.areEqual(5, seatMap.maxPerTicket);
        Assert.areEqual(1, seatMap.sections.size());
        Integer taken = 0;
        for (EventController.SeatItem it : seatMap.sections[0].seats) {
            if (it.taken) {
                taken++;
            }
        }
        Assert.areEqual(8, seatMap.sections[0].seats.size());
        Assert.areEqual(1, taken);
    }

    @IsTest
    static void twoPeopleCannotShareASeatAndAFailedBookingKeepsNothing() {
        Event__c e = ev('Seated Open');
        List<Seat__c> s = seats(3);
        RegistrationHandler.CandidateInput a = input('pa@seat.test', e.Id);
        a.seatIds = new List<Id>{ s[0].Id, s[1].Id };
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(a).outcome);

        // B asks for one of A's seats plus a free one: refused, and the free one is NOT kept
        RegistrationHandler.CandidateInput b = input('pb@seat.test', e.Id);
        b.seatIds = new List<Id>{ s[1].Id, s[2].Id };
        try {
            RegistrationHandler.registerCandidate(b);
            Assert.fail('B must not get a seat that A holds');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('taken'), ex.getMessage());
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Registration__c WHERE Contact__r.Email = 'pb@seat.test']);
        Assert.areEqual(0, [SELECT COUNT() FROM Registration_Seat__c WHERE Seat__c = :s[2].Id]);
        Assert.areEqual(6, ev('Seated Open').Remaining_Seats__c, 'only the two seats of person A are gone');

        // B takes just the free seat
        b.seatIds = new List<Id>{ s[2].Id };
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(b).outcome);
        Assert.areEqual(5, ev('Seated Open').Remaining_Seats__c);
        Assert.areEqual(3, [SELECT COUNT() FROM Registration_Seat__c WHERE Event__c = :e.Id]);
    }

    @IsTest
    static void theDatabaseItselfRefusesADoubleBooking() {
        Event__c e = ev('Seated Open');
        Seat__c s = seats(1)[0];
        RegistrationHandler.CandidateInput a = input('db@seat.test', e.Id);
        a.seatIds = new List<Id>{ s.Id };
        RegistrationHandler.registerCandidate(a);
        Registration__c reg = [SELECT Id FROM Registration__c WHERE Event__c = :e.Id];
        // bypass the handler completely: same event + same seat key
        Database.SaveResult r = Database.insert(new Registration_Seat__c(
            Registration__c = reg.Id, Event__c = e.Id, Seat__c = s.Id,
            Seat_Key__c = String.valueOf(e.Id) + '-' + String.valueOf(s.Id)), false);
        Assert.isFalse(r.isSuccess(), 'the unique seat key must block it');
    }

    @IsTest
    static void sameSeatListedTwiceCountsOnce() {
        Event__c e = ev('Seated Open');
        Seat__c s = seats(1)[0];
        RegistrationHandler.CandidateInput i = input('twice@seat.test', e.Id);
        i.seatIds = new List<Id>{ s.Id, s.Id };
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(i);
        Assert.areEqual(1, r.seatCount);
        Assert.areEqual(7, ev('Seated Open').Remaining_Seats__c);
    }

    @IsTest
    static void sameSeatOnADifferentEventIsFine() {
        Event__c e1 = ev('Seated Open');
        Event__c e2 = ev('Seated VIP');
        Seat__c s = seats(1)[0];
        RegistrationHandler.CandidateInput a = input('e1@seat.test', e1.Id);
        a.seatIds = new List<Id>{ s.Id };
        RegistrationHandler.registerCandidate(a);
        RegistrationHandler.CandidateInput b = input('e2@seat.test', e2.Id);
        b.seatIds = new List<Id>{ s.Id };
        Assert.areEqual('BOOKED', RegistrationHandler.registerCandidate(b).outcome, 'seat 1 is free for the other event');
    }

    @IsTest
    static void remainingSeatsAlwaysMatchTheSeatsHeld() {
        Event__c e = ev('Seated Open');
        List<Seat__c> s = seats(6);
        RegistrationHandler.CandidateInput a = input('c1@seat.test', e.Id);
        a.seatIds = new List<Id>{ s[0].Id, s[1].Id, s[2].Id };
        RegistrationHandler.registerCandidate(a);
        RegistrationHandler.CandidateInput b = input('c2@seat.test', e.Id);
        b.seatIds = new List<Id>{ s[3].Id, s[4].Id };
        RegistrationHandler.registerCandidate(b);
        Event__c after = ev('Seated Open');
        Integer held = [SELECT COUNT() FROM Registration_Seat__c WHERE Event__c = :e.Id];
        Decimal counted = 0;
        for (Registration__c r : [SELECT Seat_Count__c FROM Registration__c WHERE Event__c = :e.Id]) {
            counted += r.Seat_Count__c;
        }
        Assert.areEqual(5, held);
        Assert.areEqual(held, counted, 'seat rows equal the seat count on the registrations');
        Assert.areEqual(after.Max_Seats__c - held, after.Remaining_Seats__c);
    }
}
