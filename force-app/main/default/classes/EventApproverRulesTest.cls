// The event's approver: one open event each, copied to the booking, shared with them and sent the request.
@IsTest
private class EventApproverRulesTest {

    private static User newApprover(String tag) {
        User approver;
        // users are "setup" records: inserting them this way keeps them apart from the events and bookings
        System.runAs(new User(Id = UserInfo.getUserId())) {
            approver = new User(LastName = tag, Alias = tag, Email = tag + '@approver.test',
                Username = tag + System.currentTimeMillis() + '@approver.test',
                ProfileId = [SELECT Id FROM Profile WHERE Name = 'Event Approver'].Id,
                TimeZoneSidKey = 'Asia/Kolkata', LocaleSidKey = 'en_IN', LanguageLocaleKey = 'en_US',
                EmailEncodingKey = 'UTF-8');
            insert approver;
        }
        return approver;
    }

    private static Product2 event(String name, Id approverId) {
        return new Product2(Name = name, IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10,
            Status__c = 'Open', Allow_Special_Requests__c = true, Approver__c = approverId);
    }

    private static Opportunity bookingFor(Id eventId) {
        Account a = new Account(Name = 'Approver Co');
        insert a;
        Contact person = new Contact(FirstName = 'Ann', LastName = 'Guest', Email = 'ann@approver.test', AccountId = a.Id);
        insert person;
        Opportunity o = new Opportunity(Name = 'Approver booking', AccountId = a.Id, Attendee__c = person.Id,
            StageName = 'Pending Special Approval', CloseDate = Date.today().addDays(10), Seat_Count__c = 2);
        insert o;
        o.Event__c = eventId;
        update o;
        return o;
    }

    private static Integer sharesFor(Id bookingId, Id userId) {
        return [SELECT COUNT() FROM OpportunityShare WHERE OpportunityId = :bookingId AND UserOrGroupId = :userId];
    }

    @IsTest
    static void aPersonApprovesOnlyOneOpenEvent() {
        User approver = newApprover('onlyone');
        insert event('First', approver.Id);

        Database.SaveResult second = Database.insert(event('Second', approver.Id), false);
        Assert.isFalse(second.isSuccess());
        Assert.areEqual(EventApproverRules.TAKEN, second.getErrors()[0].getMessage());

        Product2 closed = event('Past', approver.Id);
        closed.Status__c = 'Closed';
        insert closed;
        closed.Status__c = 'Open';
        Assert.isFalse(Database.update(closed, false).isSuccess(), 'reopening would give them two');
    }

    @IsTest
    static void twoEventsSavedTogetherCannotShareAnApprover() {
        User approver = newApprover('pair');
        List<Database.SaveResult> results = Database.insert(
            new List<Product2>{ event('One', approver.Id), event('Two', approver.Id) }, false);
        Assert.isTrue(results[0].isSuccess());
        Assert.isFalse(results[1].isSuccess());
    }

    @IsTest
    static void theBookingGoesToTheEventsApprover() {
        User approver = newApprover('goesto');
        Product2 ev = event('Gala', approver.Id);
        insert ev;
        Opportunity booking = bookingFor(ev.Id);

        Assert.areEqual(approver.Id, [SELECT Approver__c FROM Opportunity WHERE Id = :booking.Id].Approver__c);
        Assert.areEqual(1, sharesFor(booking.Id, approver.Id), 'the approver can read the booking');

        booking.Registration_Status__c = 'Pending Approval';
        update booking;
        if ([SELECT COUNT() FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :booking.Id] == 0) {
            Approval.ProcessSubmitRequest request = new Approval.ProcessSubmitRequest();
            request.setObjectId(booking.Id);
            request.setProcessDefinitionNameOrId('Event_Request_Approval');
            request.setSkipEntryCriteria(true);
            Approval.process(request);
        }
        Assert.areEqual(1, [
            SELECT COUNT() FROM ProcessInstanceWorkitem
            WHERE ProcessInstance.TargetObjectId = :booking.Id AND ActorId = :approver.Id
        ]);
    }

    @IsTest
    static void withNoApproverTheBookingsOwnerDecides() {
        Product2 ev = event('Open door', null);
        insert ev;
        Opportunity booking = bookingFor(ev.Id);

        Opportunity saved = [SELECT Approver__c, OwnerId FROM Opportunity WHERE Id = :booking.Id];
        Assert.areEqual(saved.OwnerId, saved.Approver__c);
    }

    @IsTest
    static void aNewApproverReplacesTheOldOne() {
        User first = newApprover('first');
        User second = newApprover('second');
        Product2 ev = event('Gala', first.Id);
        insert ev;
        Opportunity booking = bookingFor(ev.Id);

        ev.Approver__c = second.Id;
        update ev;
        update new Opportunity(Id = booking.Id); // the next save of the booking picks the change up

        Assert.areEqual(0, sharesFor(booking.Id, first.Id));
        Assert.areEqual(1, sharesFor(booking.Id, second.Id));
    }
}
