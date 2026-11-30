/**
 * Tests for EventController - the three business scenarios from the Day 2 deck
 * plus de-duplication, validation and the event list.
 * Test data is created here (tests cannot see real org data).
 */
@isTest
private class EventControllerTest {

    private static Event__c makeEvent(Integer maxSeats, Boolean allowSpecial) {
        Event__c ev = new Event__c(
            Name                     = 'Test Event',
            Start_DateTime__c        = System.now().addDays(10),
            Max_Seats__c             = maxSeats,
            Allow_Special_Requests__c = allowSpecial,
            Status__c                = 'Open'
        );
        insert ev;                       // Event_Init_Seats flow sets Remaining = Max
        return ev;
    }

    private static Map<String, Object> formFor(Id eventId, String email) {
        return new Map<String, Object>{
            'firstName'       => 'Aisha',
            'lastName'        => 'Khan',
            'email'           => email,
            'phone'           => '9999999999',
            'jobTitle'        => 'Student',
            'qualification'   => 'B.Tech',
            'company'         => 'Test College',
            'yearsExperience' => '1',
            'eventId'         => String.valueOf(eventId)
        };
    }

    private static Event__c reload(Id eventId) {
        return [SELECT Remaining_Seats__c, Total_Registrations__c FROM Event__c WHERE Id = :eventId];
    }

    // SCENARIO 1 - seat available
    @isTest
    static void normalBookingConfirmsAndTakesSeat() {
        Event__c ev = makeEvent(5, false);

        Test.startTest();
        EventController.RegistrationResult res =
            EventController.registerCandidate(formFor(ev.Id, 'aisha1@example.com'));
        Test.stopTest();

        Assert.areEqual(EventController.OUTCOME_BOOKED, res.outcome);
        Registration__c reg = [SELECT Status__c, Opportunity__r.StageName FROM Registration__c WHERE Id = :res.registrationId];
        Assert.areEqual('Confirmed', reg.Status__c);
        Assert.areEqual('Closed Won', reg.Opportunity__r.StageName);
        Assert.areEqual(4, reload(ev.Id).Remaining_Seats__c, 'Seat_Engine flow should take one seat');
    }

    // SCENARIO 2 - full and no special requests: no registration, but the interest is kept
    @isTest
    static void fullEventWithoutSpecialRequestIsRejectedButInterestKept() {
        Event__c ev = makeEvent(1, false);
        ev.Remaining_Seats__c = 0;
        update ev;

        Test.startTest();
        EventController.RegistrationResult res =
            EventController.registerCandidate(formFor(ev.Id, 'aisha2@example.com'));
        Test.stopTest();

        Assert.areEqual(EventController.OUTCOME_FULL, res.outcome);
        Assert.areEqual(0, [SELECT COUNT() FROM Registration__c], 'No registration should be created');
        Opportunity opp = [SELECT StageName FROM Opportunity LIMIT 1];
        Assert.areEqual('Closed Lost', opp.StageName);
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'aisha2@example.com'], 'Lead/Contact still captured');
    }

    // SCENARIO 3 - full but special requests allowed
    @isTest
    static void fullEventWithSpecialRequestGoesPending() {
        Event__c ev = makeEvent(1, true);
        ev.Remaining_Seats__c = 0;
        update ev;

        Test.startTest();
        EventController.RegistrationResult res =
            EventController.registerCandidate(formFor(ev.Id, 'aisha3@example.com'));
        Test.stopTest();

        Assert.areEqual(EventController.OUTCOME_PENDING, res.outcome);
        Registration__c reg = [SELECT Status__c, Opportunity__r.StageName FROM Registration__c WHERE Id = :res.registrationId];
        Assert.areEqual('Pending Approval', reg.Status__c);
        Assert.areEqual('Prospecting', reg.Opportunity__r.StageName);
        Assert.areEqual(0, reload(ev.Id).Remaining_Seats__c, 'A pending request must not take a seat');
    }

    // De-duplication: same email twice -> one Contact
    @isTest
    static void returningPersonReusesTheSameContact() {
        Event__c first  = makeEvent(5, false);
        Event__c second = makeEvent(5, false);

        Test.startTest();
        EventController.registerCandidate(formFor(first.Id,  'repeat@example.com'));
        EventController.registerCandidate(formFor(second.Id, 'repeat@example.com'));
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'repeat@example.com']);
        Assert.areEqual(2, [SELECT COUNT() FROM Registration__c WHERE Contact__r.Email = 'repeat@example.com']);
    }

    @isTest
    static void missingRequiredFieldsAreRejected() {
        Event__c ev = makeEvent(5, false);
        Map<String, Object> form = formFor(ev.Id, 'x@example.com');
        form.put('lastName', '');
        try {
            EventController.registerCandidate(form);
            Assert.fail('Expected an AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('required'));
        }
    }

    @isTest
    static void openEventsListContainsFutureOpenEvents() {
        Event__c open = makeEvent(5, false);
        Event__c closed = makeEvent(5, false);
        closed.Status__c = 'Closed';
        update closed;

        List<Event__c> result = EventController.getOpenEvents();
        Set<Id> ids = new Map<Id, Event__c>(result).keySet();
        Assert.isTrue(ids.contains(open.Id));
        Assert.isFalse(ids.contains(closed.Id));
    }
}
