public without sharing class CaseEscalationHandler {

    @TestVisible private static final String ESCALATED_QUEUE = 'Escalated_Cases';

    // Sets Status = 'Escalated' on a case that has just become escalated AND is now owned
    // by the Escalated Cases queue. Closed cases are never touched.
    public static void markEscalated(List<Case> cases, Map<Id, Case> oldMap) {
        List<Case> candidates = new List<Case>();
        for (Case c : cases) {
            Case before = oldMap == null ? null : oldMap.get(c.Id);
            if (before == null || c.IsClosed || c.Status == 'Escalated') continue;
            if (c.IsEscalated && (!before.IsEscalated || c.OwnerId != before.OwnerId)) {
                candidates.add(c);
            }
        }
        if (candidates.isEmpty()) return;

        List<Group> queues = [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = :ESCALATED_QUEUE LIMIT 1];
        if (queues.isEmpty()) return;
        for (Case c : candidates) {
            if (c.OwnerId == queues[0].Id) c.Status = 'Escalated';
        }
    }
}
