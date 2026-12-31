/**
 * Backs the "Response timers" panel on the Case page: the case's SLA timers (CaseMilestone) with how long each took
 * or how long is left. The case is read with sharing first, so an agent only sees timers of a case they can open.
 */
public without sharing class SupportMilestoneController {

    public class Timer {
        @AuraEnabled public String name;
        @AuraEnabled public Integer targetMinutes;
        @AuraEnabled public Datetime startDate;
        @AuraEnabled public Datetime targetDate;
        @AuraEnabled public Datetime completionDate;
        @AuraEnabled public Boolean isCompleted;
        @AuraEnabled public Boolean isViolated;
        // working minutes the timer ran before it was completed
        @AuraEnabled public Integer elapsedMinutes;
    }

    public class Timers {
        @AuraEnabled public Boolean hasEntitlement = false;
        @AuraEnabled public String entitlementName;
        @AuraEnabled public Boolean paused = false;
        @AuraEnabled public Boolean caseClosed = false;
        @AuraEnabled public List<Timer> timers = new List<Timer>();
    }

    private with sharing class CaseAccess {
        Case load(Id caseId) {
            List<Case> rows = [
                SELECT Id, IsClosed, IsStopped, EntitlementId, Entitlement.Name FROM Case WHERE Id = :caseId LIMIT 1
            ];
            if (rows.isEmpty()) {
                throw new AuraHandledException('Case not found.');
            }
            return rows[0];
        }
    }

    @AuraEnabled
    public static Timers getTimers(Id caseId) {
        Case c = new CaseAccess().load(caseId);
        Timers out = new Timers();
        out.hasEntitlement = c.EntitlementId != null;
        out.entitlementName = c.Entitlement == null ? null : c.Entitlement.Name;
        out.paused = c.IsStopped == true && !c.IsClosed;
        out.caseClosed = c.IsClosed;
        for (CaseMilestone m : [
            SELECT MilestoneType.Name, TargetResponseInMins, StartDate, TargetDate, CompletionDate, IsCompleted, IsViolated, ElapsedTimeInMins
            FROM CaseMilestone WHERE CaseId = :caseId ORDER BY StartDate, TargetDate
        ]) {
            Timer t = new Timer();
            t.name = m.MilestoneType.Name;
            t.targetMinutes = m.TargetResponseInMins;
            t.startDate = m.StartDate;
            t.targetDate = m.TargetDate;
            t.completionDate = m.CompletionDate;
            t.isCompleted = m.IsCompleted;
            t.isViolated = m.IsViolated;
            t.elapsedMinutes = m.ElapsedTimeInMins;
            out.timers.add(t);
        }
        return out;
    }
}
