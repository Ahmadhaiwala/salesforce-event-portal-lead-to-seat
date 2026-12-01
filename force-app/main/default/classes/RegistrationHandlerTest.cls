/**
 * Tests for the seat flows (sit_engine, Event_Init_Seats), the VIP_Outcome approval flow
 * and the Block_When_Full validation rule. The flows run automatically during these tests.
 */
@isTest
private class RegistrationHandlerTest {

    private static Event__c makeEvent(Integer maxSeats, Boolean allowSpecial) {
        Event__c ev = new Event__c(
            Name                      = 'Handler Test Event',
            Start_Date__c             = System.now().addDays(10),
            Max_Seats__c              = maxSeats,
            Allow_Special_Requests__c = allowSpecial,
            Status__c                 = 'Open'
        );
        insert ev;
        return ev;
    }

    private static Opportunity makeOpp(String stage) {
        Opportunity opp = new Opportunity(Name = 'Test Opp', StageName = stage, CloseDate = Date.today().addDays(30));
        insert opp;
        return opp;
    }

    private static Registration__c makeReg(Id eventId, Id oppId, String status) {
        return new Registration__c(
            Event__c       = eventId,
            Opportunity__c = oppId,
            Email__c       = 'guest@example.com',
            First_Name__c  = 'Guest',
            Status__c      = status
        );
    }

    private static Decimal seatsLeft(Id eventId) {
        return [SELECT Remaining_Seats__c FROM Event__c WHERE Id = :eventId].Remaining_Seats__c;
    }

    // Flow: Event_Init_Seats
    @isTest
    static void newEventStartsWithAllSeatsFree() {
        Event__c ev = makeEvent(50, false);
        Assert.areEqual(50, seatsLeft(ev.Id));
    }

    // Flow: sit_engine  (Confirmed registration on create -> seat -1, Opp Closed Won)
    @isTest
    static void confirmedRegistrationRunsSeatEngineFlow() {
        Event__c ev = makeEvent(5, false);
        Opportunity opp = makeOpp('Prospecting');

        Test.startTest();
        insert makeReg(ev.Id, opp.Id, 'Confirmed');
        Test.stopTest();

        Assert.areEqual(4, seatsLeft(ev.Id));
        Assert.areEqual('Closed Won', [SELECT StageName FROM Opportunity WHERE Id = :opp.Id].StageName);
    }

    // Flow: sit_engine must ignore anything that is not Confirmed
    @isTest
    static void pendingRegistrationDoesNotTakeSeat() {
        Event__c ev = makeEvent(5, true);

        Test.startTest();
        insert makeReg(ev.Id, null, 'Pending Approval');
        Test.stopTest();

        Assert.areEqual(5, seatsLeft(ev.Id));
    }

    // Validation rule: new registration on a full event without special requests is blocked
    @isTest
    static void validationRuleBlocksFullEvent() {
        Event__c ev = makeEvent(1, false);
        ev.Remaining_Seats__c = 0;
        update ev;

        try {
            insert makeReg(ev.Id, null, 'Confirmed');
            Assert.fail('Block_When_Full should have stopped this insert');
        } catch (DmlException e) {
            Assert.isTrue(e.getMessage().contains('this event is full'));
        }
    }

    // Trigger: approval takes a seat and closes the deal
    @isTest
    static void approvalTakesSeatAndClosesOpportunity() {
        Event__c ev = makeEvent(5, true);
        Opportunity opp = makeOpp('Prospecting');
        Registration__c reg = makeReg(ev.Id, opp.Id, 'Pending Approval');
        insert reg;

        Test.startTest();
        reg.Status__c = 'Approved';
        update reg;
        Test.stopTest();

        Assert.areEqual(4, seatsLeft(ev.Id));
        Assert.areEqual('Closed Won', [SELECT StageName FROM Opportunity WHERE Id = :opp.Id].StageName);
    }

    // Trigger: a VIP may exceed capacity, but the counter never goes negative
    @isTest
    static void approvalNeverMakesSeatsNegative() {
        Event__c ev = makeEvent(1, true);
        ev.Remaining_Seats__c = 0;
        update ev;
        Registration__c reg = makeReg(ev.Id, null, 'Pending Approval');
        insert reg;

        Test.startTest();
        reg.Status__c = 'Approved';
        update reg;
        Test.stopTest();

        Assert.areEqual(0, seatsLeft(ev.Id));
    }

    // Trigger: other status changes must not touch seats
    @isTest
    static void rejectionDoesNotTouchSeats() {
        Event__c ev = makeEvent(5, true);
        Registration__c reg = makeReg(ev.Id, null, 'Pending Approval');
        insert reg;

        Test.startTest();
        reg.Status__c = 'Rejected';
        update reg;
        Test.stopTest();

        Assert.areEqual(5, seatsLeft(ev.Id));
    }

    // Bulk: 200 approvals in one transaction
    @isTest
    static void bulkApprovalOf200IsBulkSafe() {
        Event__c ev = makeEvent(500, true);
        List<Registration__c> regs = new List<Registration__c>();
        for (Integer i = 0; i < 200; i++) {
            regs.add(makeReg(ev.Id, null, 'Pending Approval'));
        }
        insert regs;

        Test.startTest();
        for (Registration__c r : regs) {
            r.Status__c = 'Approved';
        }
        update regs;
        Test.stopTest();

        Assert.areEqual(300, seatsLeft(ev.Id));
    }
}
