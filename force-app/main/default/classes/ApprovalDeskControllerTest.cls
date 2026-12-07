// The Approval Desk page: the waiting list and counts for the signed-in approver, the decided list, and approving or
// rejecting from the page. The test user (the deploying admin) is one of the two approvers named in the approval
// process, so a request submitted here is assigned to them.
@IsTest
private class ApprovalDeskControllerTest {

    @TestSetup
    static void setup() {
        insert new Product2(Name = 'Desk Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10,
            Status__c = 'Open', Allow_Special_Requests__c = true);
        Account a = new Account(Name = 'Desk Co');
        insert a;
        List<Contact> people = new List<Contact>();
        for (Integer i = 0; i < 3; i++) {
            people.add(new Contact(FirstName = 'Desk' + i, LastName = 'Person', Email = 'desk' + i + '@desk.test', AccountId = a.Id));
        }
        insert people;
        // bookings are made without the event, then given it (the "seat count" and "full event" rules only check inserts)
        List<Opportunity> bookings = new List<Opportunity>();
        for (Integer i = 0; i < 3; i++) {
            bookings.add(new Opportunity(Name = 'Desk booking ' + i, AccountId = a.Id, Attendee__c = people[i].Id,
                StageName = 'Pending Special Approval', CloseDate = Date.today().addDays(10), Seat_Count__c = 2));
        }
        insert bookings;
        Id eventId = [SELECT Id FROM Product2 WHERE Name = 'Desk Event'].Id;
        for (Opportunity o : bookings) {
            o.Event__c = eventId;
            o.Registration_Status__c = 'Pending Approval';
        }
        update bookings;
    }

    private static Id bookingId(Integer n) {
        String name = 'Desk booking ' + n;
        return [SELECT Id FROM Opportunity WHERE Name = :name].Id;
    }

    // Puts the booking into the approval process, unless a flow already did.
    private static void submit(Id id) {
        if ([SELECT COUNT() FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :id AND ProcessInstance.Status = 'Pending'] > 0) {
            return;
        }
        Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
        req.setObjectId(id);
        req.setProcessDefinitionNameOrId('Event_Request_Approval');
        req.setSkipEntryCriteria(true);
        Approval.process(req);
    }

    private static ApprovalDeskController.Waiting waitingFor(Id bookingId) {
        for (ApprovalDeskController.Waiting w : ApprovalDeskController.getDesk().waiting) {
            if (w.bookingId == bookingId) {
                return w;
            }
        }
        return null;
    }

    @IsTest
    static void aSubmittedRequestIsWaitingForTheApprover() {
        submit(bookingId(0));
        submit(bookingId(1));

        ApprovalDeskController.Desk desk = ApprovalDeskController.getDesk();
        ApprovalDeskController.Waiting w = waitingFor(bookingId(0));

        Assert.isNotNull(w, 'the request is on the list');
        Assert.isTrue(desk.waitingCount >= 2);
        Assert.areEqual(desk.waiting.size(), desk.waitingCount);
        Assert.areEqual('Desk0 Person', w.attendee);
        Assert.areEqual('Desk Event', w.eventName);
        Assert.areEqual(2, w.seats);
        Assert.areEqual(0, w.daysWaiting, 'asked today');
        Assert.isFalse(w.longWait);
        Assert.isNotNull(w.workitemId);
    }

    @IsTest
    static void approvingFromThePageApprovesTheBooking() {
        submit(bookingId(0));
        ApprovalDeskController.Waiting w = waitingFor(bookingId(0));

        String message = ApprovalDeskController.decide(w.workitemId, true, 'Welcome');

        Assert.isTrue(message.startsWith('Request approved'), message);
        Assert.areEqual('Approved', [SELECT Registration_Status__c FROM Opportunity WHERE Id = :bookingId(0)].Registration_Status__c);
        Assert.isNull(waitingFor(bookingId(0)), 'it is no longer waiting');
    }

    @IsTest
    static void rejectingFromThePageRejectsTheBooking() {
        submit(bookingId(1));
        ApprovalDeskController.Waiting w = waitingFor(bookingId(1));

        String message = ApprovalDeskController.decide(w.workitemId, false, 'Not this time');

        Assert.areEqual('Request rejected.', message);
        Opportunity o = [SELECT Registration_Status__c, StageName FROM Opportunity WHERE Id = :bookingId(1)];
        Assert.areEqual('Rejected', o.Registration_Status__c);
        Assert.isNull(waitingFor(bookingId(1)));
    }

    @IsTest
    static void decidedRequestsShowInTheHistoryWithTheComment() {
        submit(bookingId(0));
        submit(bookingId(1));
        ApprovalDeskController.decide(waitingFor(bookingId(0)).workitemId, true, 'Welcome');
        ApprovalDeskController.decide(waitingFor(bookingId(1)).workitemId, false, 'Not this time');

        ApprovalDeskController.Desk desk = ApprovalDeskController.getDesk();

        Map<Id, ApprovalDeskController.Decided> byBooking = new Map<Id, ApprovalDeskController.Decided>();
        for (ApprovalDeskController.Decided d : desk.decided) {
            byBooking.put(d.bookingId, d);
        }
        Assert.isTrue(byBooking.get(bookingId(0)).approved);
        Assert.areEqual('Welcome', byBooking.get(bookingId(0)).comments);
        Assert.isFalse(byBooking.get(bookingId(1)).approved);
        Assert.areEqual('Not this time', byBooking.get(bookingId(1)).comments);
        Assert.isTrue(desk.approvedCount >= 1);
        Assert.isTrue(desk.rejectedCount >= 1);
        Assert.areEqual(desk.decided.size(), desk.approvedCount + desk.rejectedCount);
    }

    @IsTest
    static void aRequestThatIsNotWaitingCannotBeDecided() {
        submit(bookingId(2));
        Id workitem = waitingFor(bookingId(2)).workitemId;
        ApprovalDeskController.decide(workitem, true, null);
        try {
            ApprovalDeskController.decide(workitem, true, null);
            Assert.fail('a second decision should be refused');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('no longer waiting for you'), e.getMessage());
        }
    }

    @IsTest
    static void nothingToDecideIsRefused() {
        try {
            ApprovalDeskController.decide(null, true, null);
            Assert.fail('no request given');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().length() > 0);
        }
    }

    @IsTest
    static void aNotSubmittedBookingIsNotOnTheList() {
        Assert.isNull(waitingFor(bookingId(2)), 'only submitted requests are listed');
    }
}
