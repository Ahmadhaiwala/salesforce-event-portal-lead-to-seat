// Adds the "Early Bird" price book: 20% off the ticket price for events that are more than two weeks away.
// Run after 4-prices-and-quotes.apex. Run with: sf apex run -f scripts/apex/demo/6-early-bird.apex -o <org>
// Safe to run again: it reuses the price book and the entries, and updates a price that has changed.
//
// How it is used: a booking made at least EventPricing.EARLY_BIRD_DAYS (14) days before the event starts is priced
// from this book. Closer to the event, or for an event with no entry here, the Event Tickets price applies.
// An event page shows the price that applies today, so the price drops back by itself when the early bird ends.

Decimal discount = 0.80;   // pay 80% = 20% off

// 1. the price book
List<Pricebook2> books = [SELECT Id, IsActive FROM Pricebook2 WHERE Name = :EventPricing.EARLY_BIRD_NAME LIMIT 1];
Pricebook2 early;
if (books.isEmpty()) {
    early = new Pricebook2(Name = EventPricing.EARLY_BIRD_NAME, IsActive = true,
        Description = 'Cheaper tickets for people who book at least two weeks ahead. Used instead of Event Tickets while the early bird window is open.');
    insert early;
} else {
    early = books[0];
    if (early.IsActive != true) { early.IsActive = true; update early; }
}

// 2. an entry for every priced event that is far enough away for the early bird to ever apply
Datetime farEnough = Datetime.now().addDays(14);   // keep in step with EventPricing.EARLY_BIRD_DAYS
Map<Id, Product2> events = new Map<Id, Product2>([SELECT Id, Name FROM Product2 WHERE Start_Date__c >= :farEnough]);
Map<Id, PricebookEntry> regular = new Map<Id, PricebookEntry>();
for (PricebookEntry pbe : [SELECT Product2Id, UnitPrice FROM PricebookEntry
                           WHERE Product2Id IN :events.keySet() AND Pricebook2.Name = :EventPricing.PRICEBOOK_NAME
                             AND IsActive = true AND UnitPrice > 0]) {
    regular.put(pbe.Product2Id, pbe);
}
Map<Id, PricebookEntry> existing = new Map<Id, PricebookEntry>();
for (PricebookEntry pbe : [SELECT Id, Product2Id, UnitPrice, IsActive FROM PricebookEntry
                           WHERE Pricebook2Id = :early.Id AND Product2Id IN :events.keySet()]) {
    existing.put(pbe.Product2Id, pbe);
}
List<PricebookEntry> toInsert = new List<PricebookEntry>();
List<PricebookEntry> toUpdate = new List<PricebookEntry>();
for (Id eventId : regular.keySet()) {
    Decimal price = (regular.get(eventId).UnitPrice * discount).setScale(0, RoundingMode.HALF_UP);
    PricebookEntry found = existing.get(eventId);
    if (found == null) {
        toInsert.add(new PricebookEntry(Pricebook2Id = early.Id, Product2Id = eventId, UnitPrice = price, IsActive = true));
    } else if (found.UnitPrice != price || found.IsActive != true) {
        found.UnitPrice = price;
        found.IsActive = true;
        toUpdate.add(found);
    }
}
if (!toInsert.isEmpty()) { insert toInsert; }
if (!toUpdate.isEmpty()) { update toUpdate; }
System.debug('Early Bird: ' + toInsert.size() + ' entries added, ' + toUpdate.size() + ' updated, '
    + (events.size() - regular.size()) + ' far-away events skipped (free or unpriced).');
