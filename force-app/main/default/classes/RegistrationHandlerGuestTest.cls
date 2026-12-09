// Group bookings: the booker plus one Booking_Guest__c for every other seat.
@IsTest
private class RegistrationHandlerGuestTest {

    @TestSetup
    static void setup() {
        insert new Product2(Name = 'Group Open', IsActive = true, Max_Seats__c = 10, Start_Date__c = Datetime.now().addDays(10),
            Status__c = 'Open', Allow_Special_Requests__c = false);
    }

    private static Product2 ev() {
        return [SELECT Id, Remaining_Seats__c FROM Product2 WHERE Name = 'Group Open'];
    }

    private static RegistrationHandler.GuestInput guest(String first, String last, String email) {
        RegistrationHandler.GuestInput g = new RegistrationHandler.GuestInput();
        g.firstName = first;
        g.lastName = last;
        g.email = email;
        return g;
    }

    private static RegistrationHandler.CandidateInput input(String email, Integer seats, List<RegistrationHandler.GuestInput> guests) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Gina';
        i.lastName = 'Group';
        i.email = email;
        i.eventId = ev().Id;
        i.seatCount = seats;
        i.guests = guests;
        return i;
    }

    private static void refused(RegistrationHandler.CandidateInput i, String expected) {
        try {
            RegistrationHandler.registerCandidate(i);
            Assert.fail('should have been refused: ' + expected);
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains(expected), ex.getMessage());
        }
    }

    private static void nothingBooked() {
        Id eventId = ev().Id;
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity WHERE Event__c = :eventId AND Registration_Status__c IN ('Confirmed', 'Pending Approval')]);
        Assert.areEqual(0, [SELECT COUNT() FROM Booking_Guest__c]);
        Assert.areEqual(10, ev().Remaining_Seats__c, 'the refused booking took no seats');
    }

    @IsTest
    static void aGroupBookingSavesOneGuestForEachOtherSeat() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('gina@group.test', 3, new List<RegistrationHandler.GuestInput>{
            guest(' Ben ', 'Group', 'BEN@group.test'), guest('Cy', 'Group', 'cy@group.test')
        }));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(3, r.seatCount);
        Assert.areEqual(new List<String>{ 'Ben Group', 'Cy Group' }, r.guestNames);
        Assert.areEqual(7, ev().Remaining_Seats__c);
        List<Booking_Guest__c> rows = [SELECT First_Name__c, Last_Name__c, Email__c, Opportunity__c FROM Booking_Guest__c ORDER BY CreatedDate, Email__c];
        Assert.areEqual(2, rows.size());
        Assert.areEqual('Ben', rows[0].First_Name__c, 'names are trimmed');
        Assert.areEqual('ben@group.test', rows[0].Email__c, 'emails are lower case');
        Assert.areEqual(r.opportunityId, rows[0].Opportunity__c);
    }

    @IsTest
    static void oneSeatNeedsNoGuests() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('solo@group.test', 1, new List<RegistrationHandler.GuestInput>()));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(0, r.guestNames.size());
        Assert.areEqual(0, [SELECT COUNT() FROM Booking_Guest__c]);
    }

    @IsTest
    static void aCallerThatSendsNoGuestsStillBooks() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('legacy@group.test', 2, null));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(0, [SELECT COUNT() FROM Booking_Guest__c]);
    }

    @IsTest
    static void theNumberOfGuestsMustMatchTheSeats() {
        refused(input('few@group.test', 3, new List<RegistrationHandler.GuestInput>{ guest('Ben', 'Group', 'ben@group.test') }), 'Add the details of 2 attendees');
        refused(input('many@group.test', 2, new List<RegistrationHandler.GuestInput>{
            guest('Ben', 'Group', 'ben@group.test'), guest('Cy', 'Group', 'cy@group.test')
        }), 'Add the details of 1 attendee');
        refused(input('one@group.test', 1, new List<RegistrationHandler.GuestInput>{ guest('Ben', 'Group', 'ben@group.test') }), 'no other attendees to add');
        nothingBooked();
    }

    @IsTest
    static void everyGuestNeedsANameAndAValidEmail() {
        refused(input('a@group.test', 2, new List<RegistrationHandler.GuestInput>{ guest('Ben', '', 'ben@group.test') }), 'Attendee 2: first name, last name and email are required');
        refused(input('b@group.test', 2, new List<RegistrationHandler.GuestInput>{ guest('Ben', 'Group', '') }), 'Attendee 2: first name, last name and email are required');
        refused(input('c@group.test', 3, new List<RegistrationHandler.GuestInput>{
            guest('Ben', 'Group', 'ben@group.test'), guest('Cy', 'Group', 'cy@group.com\\')
        }), 'Attendee 3: enter a valid email address');
        nothingBooked();
    }

    @IsTest
    static void noEmailCanBeUsedTwiceOnOneBooking() {
        refused(input('d@group.test', 3, new List<RegistrationHandler.GuestInput>{
            guest('Ben', 'Group', 'ben@group.test'), guest('Ben', 'Two', 'BEN@group.test')
        }), 'Attendee 3: this email is already used');
        refused(input('own@group.test', 2, new List<RegistrationHandler.GuestInput>{ guest('Me', 'Again', 'own@group.test') }), 'Attendee 2: this email is already used');
        nothingBooked();
    }

    @IsTest
    static void aGuestWhoAlreadyHoldsASeatIsRefused() {
        RegistrationHandler.registerCandidate(input('first@group.test', 2, new List<RegistrationHandler.GuestInput>{ guest('Gus', 'Guest', 'gus@group.test') }));
        // gus is a guest on the first booking
        refused(input('second@group.test', 2, new List<RegistrationHandler.GuestInput>{ guest('Gus', 'Guest', 'gus@group.test') }), 'gus@group.test already has a seat');
        // first is the booker of the first booking
        refused(input('third@group.test', 2, new List<RegistrationHandler.GuestInput>{ guest('Fay', 'First', 'first@group.test') }), 'first@group.test already has a seat');
        Assert.areEqual(1, [SELECT COUNT() FROM Booking_Guest__c], 'the refused bookings saved no guests');
        Id eventId = ev().Id;
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Event__c = :eventId AND Registration_Status__c = 'Confirmed']);
    }

    @IsTest
    static void addingSeatsNeedsAGuestForEveryNewSeat() {
        RegistrationHandler.registerCandidate(input('add@group.test', 1, new List<RegistrationHandler.GuestInput>()));
        RegistrationHandler.CandidateInput more = input('add@group.test', 2, new List<RegistrationHandler.GuestInput>{ guest('Ann', 'Add', 'ann@group.test') });
        more.addSeats = true;
        refused(more, 'Add the details of 2 attendees');

        more.guests = new List<RegistrationHandler.GuestInput>{ guest('Ann', 'Add', 'ann@group.test'), guest('Abe', 'Add', 'abe@group.test') };
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(more);
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(3, r.totalSeats);
        Assert.areEqual(2, r.guestNames.size());
        Assert.areEqual(2, [SELECT COUNT() FROM Booking_Guest__c]);
    }

    @IsTest
    static void guestsSurviveThePaymentRoundTrip() {
        // a paid booking is rebuilt from the saved request (Payment__c.Request_JSON__c)
        RegistrationHandler.CandidateInput saved = input('paid@group.test', 2, new List<RegistrationHandler.GuestInput>{ guest('Pat', 'Paid', 'pat@group.test') });
        RegistrationHandler.CandidateInput rebuilt = (RegistrationHandler.CandidateInput) JSON.deserialize(JSON.serialize(saved), RegistrationHandler.CandidateInput.class);
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerPaid(rebuilt, new Payment__c());
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(new List<String>{ 'Pat Paid' }, r.guestNames);
    }

    @IsTest
    static void myTicketsListsTheGuests() {
        RegistrationHandler.registerCandidate(input('list@group.test', 3, new List<RegistrationHandler.GuestInput>{
            guest('Ben', 'Group', 'ben@group.test'), guest('Cy', 'Group', 'cy@group.test')
        }));
        List<TicketLookup.Ticket> tickets = TicketLookup.find('list@group.test');
        Assert.areEqual(1, tickets.size());
        Assert.areEqual(2, tickets[0].guests.size());
        Assert.isTrue(tickets[0].guests.contains('Ben Group') && tickets[0].guests.contains('Cy Group'));
    }

    @IsTest
    static void everyGuestGetsTheirOwnMail() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('mail@group.test', 3, new List<RegistrationHandler.GuestInput>{
            guest('Ben', 'Group', 'ben@group.test'), guest('Cy', 'Group', 'cy@group.test')
        }));
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        BookingEmails.sendToGuests(new Set<Id>{ r.opportunityId }, 'APPROVED');
        Assert.areEqual(before + 1, Limits.getEmailInvocations(), 'the guests are mailed in one batch');
        Integer after = Limits.getEmailInvocations();
        BookingEmails.sendToGuests(new Set<Id>(), 'APPROVED');
        Assert.areEqual(after, Limits.getEmailInvocations(), 'no bookings, no mail');
        Test.stopTest();
    }
}
