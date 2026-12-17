/**
 * Tests for support deadlines: a new case gets the Event Support entitlement and its two timers, an agent's email
 * completes the First Response timer, "Waiting on customer" stops the clock, and closing completes Resolve Case.
 */
@IsTest
private class CaseSlaTest {

    @TestSetup
    static void setup() {
        insert new Account(Name = 'Event Support Customers');
        CaseSlaSetup.run();
    }

    private static Case newCase() {
        Case c = new Case(Subject = 'Ticket email never came', Origin = 'Web', Priority = 'Medium', SuppliedEmail = 'sla@test.example');
        insert c;
        return c;
    }

    private static Map<String, CaseMilestone> timers(Id caseId) {
        Map<String, CaseMilestone> out = new Map<String, CaseMilestone>();
        for (CaseMilestone m : [
            SELECT MilestoneType.Name, IsCompleted, IsViolated, TargetResponseInMins, TargetDate FROM CaseMilestone WHERE CaseId = :caseId
        ]) {
            out.put(m.MilestoneType.Name, m);
        }
        return out;
    }

    @IsTest
    static void aNewCaseGetsTheEntitlementAndBothTimers() {
        Case c = newCase();
        Assert.areEqual(CaseSla.DEFAULT_ENTITLEMENT, [SELECT Entitlement.Name FROM Case WHERE Id = :c.Id].Entitlement.Name);
        Map<String, CaseMilestone> t = timers(c.Id);
        Assert.areEqual(2, t.size(), String.join(new List<String>(t.keySet()), ','));
        Assert.areEqual(60, t.get(CaseSla.FIRST_RESPONSE).TargetResponseInMins);
        Assert.areEqual(480, t.get(CaseSla.RESOLVE).TargetResponseInMins);
        Assert.isFalse(t.get(CaseSla.FIRST_RESPONSE).IsCompleted);
    }

    @IsTest
    static void anEmailToTheCustomerCompletesTheFirstResponseTimerOnly() {
        Case c = newCase();
        insert new EmailMessage(ParentId = c.Id, Subject = 'Re', TextBody = 'Hello', ToAddress = 'sla@test.example', Incoming = false, Status = '3');
        Map<String, CaseMilestone> t = timers(c.Id);
        Assert.isTrue(t.get(CaseSla.FIRST_RESPONSE).IsCompleted, 'the agent answered');
        Assert.isFalse(t.get(CaseSla.RESOLVE).IsCompleted, 'not resolved yet');
    }

    @IsTest
    static void anEmailFromTheCustomerIsNotAResponse() {
        Case c = newCase();
        insert new EmailMessage(ParentId = c.Id, Subject = 'Hi', TextBody = 'Still waiting', FromAddress = 'sla@test.example', Incoming = true, Status = '0');
        Assert.isFalse(timers(c.Id).get(CaseSla.FIRST_RESPONSE).IsCompleted);
    }

    @IsTest
    static void waitingOnTheCustomerStopsTheClockAndWorkingStartsItAgain() {
        Case c = newCase();
        update new Case(Id = c.Id, Status = CaseSla.WAITING);
        Assert.isTrue([SELECT IsStopped FROM Case WHERE Id = :c.Id].IsStopped, 'the customer holds it up');
        update new Case(Id = c.Id, Status = 'Working');
        Assert.isFalse([SELECT IsStopped FROM Case WHERE Id = :c.Id].IsStopped);
    }

    @IsTest
    static void closingTheCaseCompletesTheResolveTimer() {
        Case c = newCase();
        update new Case(Id = c.Id, Status = 'Closed');
        Assert.isTrue(timers(c.Id).get(CaseSla.RESOLVE).IsCompleted);
    }

    @IsTest
    static void theTimersPanelShowsTheTimersOfACase() {
        Case c = newCase();
        insert new EmailMessage(ParentId = c.Id, Subject = 'Re', TextBody = 'Hello', ToAddress = 'sla@test.example', Incoming = false, Status = '3');
        SupportMilestoneController.Timers shown = SupportMilestoneController.getTimers(c.Id);
        Assert.isTrue(shown.hasEntitlement);
        Assert.areEqual(CaseSla.DEFAULT_ENTITLEMENT, shown.entitlementName);
        Assert.areEqual(2, shown.timers.size());
        Assert.isFalse(shown.paused);
        Boolean sawDone = false;
        for (SupportMilestoneController.Timer t : shown.timers) {
            if (t.name == CaseSla.FIRST_RESPONSE) {
                sawDone = t.isCompleted;
            }
        }
        Assert.isTrue(sawDone);
    }

    @IsTest
    static void withoutTheEntitlementACaseSimplyHasNoTimers() {
        delete [SELECT Id FROM Entitlement];
        Case c = newCase();
        Assert.areEqual(0, timers(c.Id).size());
        Assert.isFalse(SupportMilestoneController.getTimers(c.Id).hasEntitlement);
    }
}
