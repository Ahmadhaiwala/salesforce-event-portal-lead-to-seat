// Called by the Opportunity_VIP_Outcome flow when a special request is approved.
// Closes the attendee's open Lead FOR THAT EVENT ONLY. A Lead is tied to its event by a line in its
// Description ("Special request pending approval: <event> (REG-0001)"), and a long text field cannot be
// filtered in a flow, which is why this is Apex.
public without sharing class CloseEventLeads {

    public class Request {
        @InvocableVariable(label='Booking (Opportunity) Id' required=true)
        public Id opportunityId;
    }

    @InvocableMethod(label='Close the open Leads for this booking\'s event' description='Closes this attendee\'s open Leads that are about the booking\'s event. Leads about other events stay open.')
    public static void run(List<Request> requests) {
        Set<Id> oppIds = new Set<Id>();
        for (Request r : requests) {
            if (r != null && r.opportunityId != null) {
                oppIds.add(r.opportunityId);
            }
        }
        if (oppIds.isEmpty()) {
            return;
        }

        // email -> event names, from the bookings
        Map<String, Set<String>> eventsByEmail = new Map<String, Set<String>>();
        for (Opportunity o : [
            SELECT Attendee__r.Email, Event__r.Name FROM Opportunity
            WHERE Id IN :oppIds AND Attendee__c != null AND Event__c != null
        ]) {
            String email = o.Attendee__r.Email == null ? null : o.Attendee__r.Email.trim().toLowerCase();
            if (String.isBlank(email)) {
                continue;
            }
            if (!eventsByEmail.containsKey(email)) {
                eventsByEmail.put(email, new Set<String>());
            }
            eventsByEmail.get(email).add(o.Event__r.Name);
        }
        if (eventsByEmail.isEmpty()) {
            return;
        }

        List<Lead> toClose = new List<Lead>();
        for (Lead l : [
            SELECT Id, Email, Description FROM Lead
            WHERE Email IN :eventsByEmail.keySet() AND IsConverted = false AND Status != 'Closed - Not Converted'
        ]) {
            Set<String> names = eventsByEmail.get(l.Email.toLowerCase());
            if (names != null && isAbout(l.Description, names)) {
                l.Status = 'Closed - Not Converted';
                toClose.add(l);
            }
        }
        if (!toClose.isEmpty()) {
            Database.DMLOptions dml = new Database.DMLOptions();
            dml.DuplicateRuleHeader.allowSave = true;
            dml.DuplicateRuleHeader.runAsCurrentUser = true;
            Database.update(toClose, dml);
        }
    }

    // True when a line of the Description names one of the events.
    private static Boolean isAbout(String description, Set<String> eventNames) {
        if (String.isBlank(description)) {
            return false;
        }
        for (String line : description.split('\n')) {
            String t = line.trim();
            for (String name : eventNames) {
                String pending = 'Special request pending approval: ' + name;
                if (t == 'Interested in: ' + name || t == pending || t.startsWith(pending + ' (')) {
                    return true;
                }
            }
        }
        return false;
    }
}
