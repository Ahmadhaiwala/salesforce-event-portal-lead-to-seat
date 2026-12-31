// A user can be the approver of only one open event at a time.
// "without sharing": every open event must be checked, whoever is saving.
public without sharing class EventApproverRules {

    public static final String TAKEN = 'This person already approves another open event.';

    public static void oneOpenEventEach(List<Product2> events, Map<Id, Product2> before) {
        List<Product2> toCheck = new List<Product2>();
        Set<Id> approvers = new Set<Id>();
        for (Product2 ev : events) {
            Product2 old = before == null ? null : before.get(ev.Id);
            // only when the approver or the status moves: bookings also save the event, to change its seat counts
            Boolean moved = old == null || old.Approver__c != ev.Approver__c || old.Status__c != ev.Status__c;
            if (moved && ev.Approver__c != null && ev.Status__c == 'Open') {
                toCheck.add(ev);
                approvers.add(ev.Approver__c);
            }
        }
        if (toCheck.isEmpty()) {
            return;
        }
        Map<Id, Id> holders = new Map<Id, Id>(); // approver -> the open event they already have
        for (Product2 ev : [SELECT Id, Approver__c FROM Product2 WHERE Status__c = 'Open' AND Approver__c IN :approvers]) {
            holders.put(ev.Approver__c, ev.Id);
        }
        Set<Id> inThisSave = new Set<Id>();
        for (Product2 ev : toCheck) {
            Boolean elsewhere = holders.containsKey(ev.Approver__c) && holders.get(ev.Approver__c) != ev.Id;
            if (elsewhere || !inThisSave.add(ev.Approver__c)) {
                ev.Approver__c.addError(TAKEN);
            }
        }
    }

    // The approval process cannot send a request to nobody: with no approver on the event, the booking's owner
    // (the event's organizer) decides. Runs after the Opportunity VIP Prep flow has copied the event's approver.
    public static void fillBlankApprover(List<Opportunity> bookings) {
        for (Opportunity o : bookings) {
            if (o.Approver__c == null) {
                o.Approver__c = o.OwnerId;
            }
        }
    }

    // Bookings are private, so each one is shared (read only) with its approver. Changing a booking's owner
    // removes manual shares, so the share is made again then.
    public static void shareBookings(List<Opportunity> bookings, Map<Id, Opportunity> before) {
        List<OpportunityShare> shares = new List<OpportunityShare>();
        Map<Id, Id> formerApprovers = new Map<Id, Id>(); // booking -> the approver it no longer has
        for (Opportunity o : bookings) {
            Opportunity old = before == null ? null : before.get(o.Id);
            if (old != null && old.Approver__c == o.Approver__c && old.OwnerId == o.OwnerId) {
                continue;
            }
            if (old != null && old.Approver__c != null && old.Approver__c != o.Approver__c) {
                formerApprovers.put(o.Id, old.Approver__c);
            }
            if (o.Approver__c != null && o.Approver__c != o.OwnerId) {
                shares.add(new OpportunityShare(OpportunityId = o.Id, UserOrGroupId = o.Approver__c,
                    OpportunityAccessLevel = 'Read'));
            }
        }
        if (!formerApprovers.isEmpty()) {
            List<OpportunityShare> stale = new List<OpportunityShare>();
            for (OpportunityShare share : [
                SELECT Id, OpportunityId, UserOrGroupId FROM OpportunityShare
                WHERE OpportunityId IN :formerApprovers.keySet() AND RowCause = 'Manual'
            ]) {
                if (formerApprovers.get(share.OpportunityId) == share.UserOrGroupId) {
                    stale.add(share);
                }
            }
            delete stale;
        }
        // a share that cannot be made (say, an inactive user) must not stop the booking itself
        for (Database.SaveResult result : Database.insert(shares, false)) {
            if (!result.isSuccess()) {
                System.debug(LoggingLevel.WARN, 'Booking not shared with its approver: ' + result.getErrors()[0].getMessage());
            }
        }
    }
}
