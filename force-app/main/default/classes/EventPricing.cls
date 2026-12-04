// Ticket prices and quotes for event bookings.
//
// An event is a Product2. Its ticket price is the PricebookEntry of that Product2 in the
// "Event Tickets" price book (one price per ticket, in the org currency). A booking is an Opportunity, and
// pricing a booking adds two things to it:
//   1. an Opportunity Product (OpportunityLineItem): the event, quantity = seats, unit price = ticket price,
//      so the Opportunity Amount becomes seats x price;
//   2. a Quote (with one Quote Line Item) for the same seats and price, ready to be paid later.
// Free events (price 0) and events without a price in the price book are left alone: no line, no quote.
//
// "without sharing" and API 62.0 for the same guest-user reasons as EventController and RegistrationHandler.
public without sharing class EventPricing {

    public static final String PRICEBOOK_NAME = 'Event Tickets';

    // The "Early Bird" price book holds a cheaper price for some events. It applies to a booking made at least
    // EARLY_BIRD_DAYS days before the event starts; later bookings pay the Event Tickets price. An event with no
    // Early Bird entry always pays the Event Tickets price.
    public static final String EARLY_BIRD_NAME = 'Early Bird';
    @TestVisible private static final Integer EARLY_BIRD_DAYS = 14;

    // The ticket price entries for these events (event Product2 Id -> entry): the Early Bird entry while the
    // early bird window is open and the event has one, otherwise the Event Tickets entry. Events with no active
    // price are simply missing from the map.
    public static Map<Id, PricebookEntry> entriesFor(Set<Id> eventIds) {
        Map<Id, PricebookEntry> result = new Map<Id, PricebookEntry>();
        if (eventIds == null || eventIds.isEmpty()) {
            return result;
        }
        Map<Id, PricebookEntry> standard = new Map<Id, PricebookEntry>();
        Map<Id, PricebookEntry> early = new Map<Id, PricebookEntry>();
        for (PricebookEntry pbe : [
            SELECT Id, Product2Id, Pricebook2Id, UnitPrice, Pricebook2.Name
            FROM PricebookEntry
            WHERE Product2Id IN :eventIds AND Pricebook2.Name IN (:PRICEBOOK_NAME, :EARLY_BIRD_NAME)
              AND Pricebook2.IsActive = true AND IsActive = true
        ]) {
            if (pbe.Pricebook2.Name == EARLY_BIRD_NAME) {
                early.put(pbe.Product2Id, pbe);
            } else {
                standard.put(pbe.Product2Id, pbe);
            }
        }
        Datetime earlyUntil = Datetime.now().addDays(EARLY_BIRD_DAYS);
        for (Product2 ev : [SELECT Id, Start_Date__c FROM Product2 WHERE Id IN :eventIds]) {
            PricebookEntry e = early.get(ev.Id);
            Boolean earlyOpen = isPriced(e) && ev.Start_Date__c != null && ev.Start_Date__c >= earlyUntil;
            PricebookEntry pick = earlyOpen ? e : standard.get(ev.Id);
            if (pick != null) {
                result.put(ev.Id, pick);
            }
        }
        return result;
    }

    // True when this entry is the Early Bird price.
    public static Boolean isEarlyBird(PricebookEntry pbe) {
        return pbe != null && pbe.Pricebook2 != null && pbe.Pricebook2.Name == EARLY_BIRD_NAME;
    }

    // True when this entry is worth putting on a booking (a real, above-zero price).
    public static Boolean isPriced(PricebookEntry pbe) {
        return pbe != null && pbe.UnitPrice != null && pbe.UnitPrice > 0;
    }

    // Adds the ticket line and the Quote to bookings that already exist (inserted with their event, seat count
    // and attendee). Bookings that already have a line are skipped, so it is safe to run twice.
    // Never throws: a pricing problem must not undo a booking that has already been saved. Returns how many
    // bookings were priced; problems are written to the debug log.
    public static Integer priceBookings(List<Opportunity> bookings) {
        Set<Id> eventIds = new Set<Id>();
        Set<Id> oppIds = new Set<Id>();
        Set<Id> contactIds = new Set<Id>();
        for (Opportunity o : bookings) {
            if (o.Event__c != null) {
                eventIds.add(o.Event__c);
                oppIds.add(o.Id);
            }
            if (o.Attendee__c != null) {
                contactIds.add(o.Attendee__c);
            }
        }
        Map<Id, PricebookEntry> entries = entriesFor(eventIds);
        if (entries.isEmpty()) {
            return 0;
        }

        Set<Id> alreadyPriced = new Set<Id>();
        for (OpportunityLineItem li : [SELECT OpportunityId FROM OpportunityLineItem WHERE OpportunityId IN :oppIds]) {
            alreadyPriced.add(li.OpportunityId);
        }
        Map<Id, Contact> contacts = new Map<Id, Contact>([SELECT Id, Email FROM Contact WHERE Id IN :contactIds]);

        // 1. the Opportunity Product on each booking (this also puts the booking on the Event Tickets price book)
        List<Opportunity> toPrice = new List<Opportunity>();
        List<OpportunityLineItem> lines = new List<OpportunityLineItem>();
        for (Opportunity o : bookings) {
            PricebookEntry pbe = o.Event__c == null ? null : entries.get(o.Event__c);
            if (!isPriced(pbe) || alreadyPriced.contains(o.Id)) {
                continue;
            }
            toPrice.add(o);
            lines.add(new OpportunityLineItem(
                OpportunityId = o.Id,
                PricebookEntryId = pbe.Id,
                Quantity = seatsOf(o),
                UnitPrice = pbe.UnitPrice
            ));
        }
        if (lines.isEmpty()) {
            return 0;
        }
        List<Database.SaveResult> lineResults = Database.insert(lines, false);

        // 2. a Quote and its line, only for bookings whose line was saved
        List<Opportunity> quotable = new List<Opportunity>();
        List<Quote> quotes = new List<Quote>();
        List<PricebookEntry> quoteEntries = new List<PricebookEntry>();
        for (Integer i = 0; i < lineResults.size(); i++) {
            Opportunity o = toPrice[i];
            if (!lineResults[i].isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'EventPricing: could not add the ticket to ' + o.Id + ': ' + lineResults[i].getErrors()[0].getMessage());
                continue;
            }
            PricebookEntry pbe = entries.get(o.Event__c);
            Contact c = contacts.get(o.Attendee__c);
            quotable.add(o);
            quoteEntries.add(pbe);
            quotes.add(new Quote(
                Name = ('Quote - ' + o.Name).left(255),
                OpportunityId = o.Id,
                Pricebook2Id = pbe.Pricebook2Id,
                ContactId = o.Attendee__c,
                Email = c == null ? null : c.Email,
                ExpirationDate = o.CloseDate
            ));
        }
        if (quotes.isEmpty()) {
            return 0;
        }
        List<Database.SaveResult> quoteResults = Database.insert(quotes, false);

        List<QuoteLineItem> quoteLines = new List<QuoteLineItem>();
        for (Integer i = 0; i < quoteResults.size(); i++) {
            if (!quoteResults[i].isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'EventPricing: could not create the quote for ' + quotable[i].Id + ': ' + quoteResults[i].getErrors()[0].getMessage());
                continue;
            }
            quoteLines.add(new QuoteLineItem(
                QuoteId = quotes[i].Id,
                PricebookEntryId = quoteEntries[i].Id,
                Quantity = seatsOf(quotable[i]),
                UnitPrice = quoteEntries[i].UnitPrice
            ));
        }
        Integer priced = 0;
        if (!quoteLines.isEmpty()) {
            for (Database.SaveResult r : Database.insert(quoteLines, false)) {
                if (r.isSuccess()) {
                    priced++;
                } else {
                    System.debug(LoggingLevel.ERROR, 'EventPricing: could not add the ticket to a quote: ' + r.getErrors()[0].getMessage());
                }
            }
        }
        return priced;
    }

    private static Decimal seatsOf(Opportunity o) {
        return o.Seat_Count__c == null || o.Seat_Count__c < 1 ? 1 : o.Seat_Count__c;
    }
}
