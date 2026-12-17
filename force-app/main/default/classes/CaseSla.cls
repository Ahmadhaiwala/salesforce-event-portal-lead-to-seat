/**
 * Support deadlines (Salesforce Entitlement Management). Every case gets the "Event Support" entitlement, whose process
 * (Event_Support_SLA) starts two timers on the case: First Response to Customer (1 hour) and Resolve Case (8 working
 * hours of Support Hours). This class is the glue the process cannot do by itself:
 *
 *   prepare         before a case is saved: give it the default entitlement when it has none (so the timers start), and
 *                   stop the clock while the case is "Waiting on customer" (the customer holds it up, not us)
 *   completeTimers  mark a timer done: First Response when an agent emails the customer (EmailMessageSla trigger),
 *                   Resolve Case when the case is closed (CaseSla trigger)
 *
 * Never throws: an SLA problem must not stop a case from being saved or an email from being logged.
 * The "Event Support" entitlement is data, not metadata: scripts/apex/seed-entitlement.apex creates it. Without it
 * cases simply get no timers.
 */
public without sharing class CaseSla {

    public static final String DEFAULT_ENTITLEMENT = 'Event Support';
    public static final String WAITING = 'Waiting on customer';
    public static final String FIRST_RESPONSE = 'First Response to Customer';
    public static final String RESOLVE = 'Resolve Case';

    private static Id cachedEntitlement;
    private static Boolean looked = false;

    public static void prepare(List<Case> cases) {
        Id entitlement = defaultEntitlementId();
        for (Case c : cases) {
            if (c.EntitlementId == null && entitlement != null && !c.IsClosed) {
                c.EntitlementId = entitlement;
            }
            c.IsStopped = c.Status == WAITING;
        }
    }

    // Closing a case completes its Resolve Case timer.
    public static void afterCasesUpdated(List<Case> cases, Map<Id, Case> oldMap) {
        Set<Id> closed = new Set<Id>();
        for (Case c : cases) {
            Case before = oldMap.get(c.Id);
            if (c.IsClosed && before != null && !before.IsClosed) {
                closed.add(c.Id);
            }
        }
        completeTimers(closed, RESOLVE);
    }

    // An email an agent sent to the customer is the first response.
    public static void afterEmailsSent(List<EmailMessage> mails) {
        Set<Id> cases = new Set<Id>();
        for (EmailMessage m : mails) {
            if (m.Incoming != true && m.ParentId != null && String.valueOf(m.ParentId).startsWith('500')) {
                cases.add(m.ParentId);
            }
        }
        completeTimers(cases, FIRST_RESPONSE);
    }

    public static void completeTimers(Set<Id> caseIds, String milestoneName) {
        if (caseIds == null || caseIds.isEmpty()) {
            return;
        }
        try {
            List<CaseMilestone> open = [
                SELECT Id FROM CaseMilestone
                WHERE CaseId IN :caseIds AND IsCompleted = false AND MilestoneType.Name = :milestoneName
            ];
            for (CaseMilestone m : open) {
                m.CompletionDate = System.now();
            }
            if (!open.isEmpty()) {
                update open;
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'CaseSla: could not complete ' + milestoneName + ': ' + e.getMessage());
        }
    }

    @TestVisible
    private static Id defaultEntitlementId() {
        if (!looked) {
            looked = true;
            try {
                List<Entitlement> found = [
                    SELECT Id FROM Entitlement WHERE Name = :DEFAULT_ENTITLEMENT AND Status = 'Active' LIMIT 1
                ];
                cachedEntitlement = found.isEmpty() ? null : found[0].Id;
            } catch (Exception e) {
                cachedEntitlement = null;
            }
        }
        return cachedEntitlement;
    }
}
