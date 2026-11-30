/**
 * RegistrationHandler - logic for RegistrationTrigger (the trigger only delegates here).
 *
 * Why this exists: when the Event Owner APPROVES a VIP request on a full event, the
 * registration changes Pending Approval -> Approved. The Seat_Engine flow only reacts
 * to a Registration being CREATED as Confirmed, so this handler covers the approval case:
 *   - takes one seat off the Event (never below 0 - a VIP may exceed capacity)
 *   - marks the linked Opportunity Closed Won
 *
 * Bulk safe: collects Ids first, then ONE query and ONE update per object (no SOQL/DML in loops).
 * Race safe: the Event rows are read FOR UPDATE, so concurrent approvals cannot overwrite each other.
 */
public with sharing class RegistrationHandler {

    // Recursion guard. A Set of Ids (not a single Boolean) so that a bulk load of more than
    // 200 records, which fires the trigger several times in one transaction, is still processed.
    private static Set<Id> alreadyProcessed = new Set<Id>();

    public static void onAfterUpdate(List<Registration__c> newList, Map<Id, Registration__c> oldMap) {
        Map<Id, Integer> seatsByEvent = new Map<Id, Integer>();
        Set<Id> opportunityIds = new Set<Id>();

        for (Registration__c reg : newList) {
            Registration__c before = oldMap.get(reg.Id);
            Boolean justApproved = reg.Status__c == 'Approved' && before.Status__c != 'Approved';
            if (!justApproved || alreadyProcessed.contains(reg.Id)) {
                continue;
            }
            alreadyProcessed.add(reg.Id);

            Integer soFar = seatsByEvent.containsKey(reg.Event__c) ? seatsByEvent.get(reg.Event__c) : 0;
            seatsByEvent.put(reg.Event__c, soFar + 1);

            if (reg.Opportunity__c != null) {
                opportunityIds.add(reg.Opportunity__c);
            }
        }

        if (seatsByEvent.isEmpty()) {
            return;
        }

        // Lock the Event rows, then subtract the seats taken.
        List<Event__c> events = [
            SELECT Id, Remaining_Seats__c
            FROM Event__c
            WHERE Id IN :seatsByEvent.keySet()
            FOR UPDATE
        ];
        for (Event__c ev : events) {
            Decimal current = ev.Remaining_Seats__c == null ? 0 : ev.Remaining_Seats__c;
            Decimal left    = current - seatsByEvent.get(ev.Id);
            ev.Remaining_Seats__c = left < 0 ? 0 : left;
        }
        update events;

        if (!opportunityIds.isEmpty()) {
            List<Opportunity> opps = [SELECT Id, StageName FROM Opportunity WHERE Id IN :opportunityIds];
            for (Opportunity opp : opps) {
                opp.StageName = 'Closed Won';
            }
            update opps;
        }
    }
}
