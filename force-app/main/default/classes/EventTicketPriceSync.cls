// Keeps an event's price book entries in step with the Ticket Type and Ticket Price typed on the event, so the
// organizer never has to open a price book. Booking and payment code still reads the price book (EventPricing).
//   Paid: the price is written to the standard price book (Salesforce needs that one first) and to Event Tickets.
//   Free: the Event Tickets and Early Bird prices are switched off.
// Events with no Ticket Type are left alone, so prices set by hand keep working.
// Early Bird prices are still set by hand.
// "without sharing": the organizer saving the event needs no access to price books.
public without sharing class EventTicketPriceSync {

    public static void sync(List<Product2> events, Map<Id, Product2> before) {
        Map<Id, Decimal> paid = new Map<Id, Decimal>();
        Set<Id> free = new Set<Id>();
        for (Product2 ev : events) {
            Product2 old = before == null ? null : before.get(ev.Id);
            // bookings save the event to change its seat counts: nothing to do unless the price fields moved
            if (old != null && old.Ticket_Type__c == ev.Ticket_Type__c && old.Ticket_Price__c == ev.Ticket_Price__c) {
                continue;
            }
            if (ev.Ticket_Type__c == 'Paid' && ev.Ticket_Price__c != null && ev.Ticket_Price__c > 0) {
                paid.put(ev.Id, ev.Ticket_Price__c);
            } else if (ev.Ticket_Type__c == 'Free' && old != null) {
                free.add(ev.Id);
            }
        }
        if (!free.isEmpty()) {
            switchOff(free);
        }
        if (!paid.isEmpty()) {
            // order matters: a custom price book entry needs the standard one to exist
            write(standardPricebookId(), paid);
            List<Pricebook2> tickets = [
                SELECT Id FROM Pricebook2 WHERE Name = :EventPricing.PRICEBOOK_NAME AND IsActive = true LIMIT 1
            ];
            if (tickets.isEmpty()) {
                for (Id id : paid.keySet()) {
                    Trigger.newMap.get(id).addError('There is no active "' + EventPricing.PRICEBOOK_NAME + '" price book.');
                }
                return;
            }
            write(tickets[0].Id, paid);
        }
    }

    private static void write(Id pricebookId, Map<Id, Decimal> prices) {
        Map<Id, PricebookEntry> existing = new Map<Id, PricebookEntry>();
        for (PricebookEntry e : [
            SELECT Id, Product2Id FROM PricebookEntry WHERE Pricebook2Id = :pricebookId AND Product2Id IN :prices.keySet()
        ]) {
            existing.put(e.Product2Id, e);
        }
        List<PricebookEntry> changes = new List<PricebookEntry>();
        for (Id eventId : prices.keySet()) {
            PricebookEntry e = existing.get(eventId);
            if (e == null) {
                e = new PricebookEntry(Pricebook2Id = pricebookId, Product2Id = eventId);
            }
            e.UnitPrice = prices.get(eventId);
            e.IsActive = true;
            changes.add(e);
        }
        upsert changes;
    }

    private static void switchOff(Set<Id> eventIds) {
        List<PricebookEntry> entries = [
            SELECT Id FROM PricebookEntry
            WHERE Product2Id IN :eventIds AND IsActive = true
              AND Pricebook2.Name IN (:EventPricing.PRICEBOOK_NAME, :EventPricing.EARLY_BIRD_NAME)
        ];
        for (PricebookEntry e : entries) {
            e.IsActive = false;
        }
        update entries;
    }

    private static Id standardPricebookId() {
        // tests cannot query the standard price book, they are handed its id
        return Test.isRunningTest()
            ? Test.getStandardPricebookId()
            : [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1].Id;
    }
}
