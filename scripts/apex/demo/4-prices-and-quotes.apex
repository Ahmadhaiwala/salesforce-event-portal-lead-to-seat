// Adds dummy ticket prices to the 16 demo events and prices the bookings that already exist.
// Run after 2-events-and-bookings.apex. Run with: sf apex run -f scripts/apex/demo/4-prices-and-quotes.apex -o <org>
// Safe to run again: it reuses the price book and the prices, and skips bookings that already have a ticket line.
//
//   1. the "Event Tickets" price book (a custom price book, separate from the sample "Standard" one)
//   2. a Standard Price Book entry for every event (Salesforce needs one before any other price book can price a product)
//   3. an Event Tickets entry for every event: the price of ONE ticket, in rupees (shown as ₹ on the site)
//   4. every Confirmed, Approved and Pending Approval booking gets its ticket line (seats x price) and a Quote
//      (Interest List and Rejected bookings are not priced). Free events (price 0) get no line and no quote.

Map<String, Decimal> prices = new Map<String, Decimal>{
    'AI Masterclass' => 1499, 'Cloud Expo Bangalore' => 999, 'Robotics 101' => 599, 'Data Science Summit' => 1999,
    'Design Jam Live' => 799, 'Cloud Security Workshop' => 1299, 'Salesforce Admin Day' => 899, 'Hackathon Night' => 249,
    'Intro to Flows (online)' => 199, 'Apex Bootcamp' => 1499, 'Experience Cloud Meetup' => 299, 'Data Cloud Deep Dive' => 1199,
    'Women in Tech Summit' => 699, 'Admin Appreciation Day' => 0, 'Spring Hackathon' => 349, 'Product Launch Night' => 499
};

// 1. the price book
List<Pricebook2> books = [SELECT Id, IsActive FROM Pricebook2 WHERE Name = :EventPricing.PRICEBOOK_NAME LIMIT 1];
Pricebook2 book;
if (books.isEmpty()) {
    book = new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true,
        Description = 'One price per ticket for each event. Quotes and booking amounts are priced from here.');
    insert book;
} else {
    book = books[0];
    if (book.IsActive != true) { book.IsActive = true; update book; }
}
Id standardId = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1].Id;

// 2 + 3. the prices
List<Product2> events = [SELECT Id, Name FROM Product2 WHERE Start_Date__c != null];
Set<Id> eventIds = new Map<Id, Product2>(events).keySet();
Map<String, PricebookEntry> existing = new Map<String, PricebookEntry>();   // "<pricebook>|<product>" -> entry
for (PricebookEntry pbe : [SELECT Id, Pricebook2Id, Product2Id, UnitPrice, IsActive FROM PricebookEntry
                           WHERE Product2Id IN :eventIds AND Pricebook2Id IN (:standardId, :book.Id)]) {
    existing.put(pbe.Pricebook2Id + '|' + pbe.Product2Id, pbe);
}
List<PricebookEntry> toInsert = new List<PricebookEntry>();
List<PricebookEntry> toUpdate = new List<PricebookEntry>();
Integer unpriced = 0;
// the standard entries first: the Event Tickets entries are inserted in a second step
for (Integer pass = 0; pass < 2; pass++) {
    Id bookId = pass == 0 ? standardId : book.Id;
    for (Product2 ev : events) {
        if (!prices.containsKey(ev.Name)) {
            if (pass == 0) { unpriced++; }
            continue;
        }
        Decimal price = prices.get(ev.Name);
        PricebookEntry found = existing.get(bookId + '|' + ev.Id);
        if (found == null) {
            toInsert.add(new PricebookEntry(Pricebook2Id = bookId, Product2Id = ev.Id, UnitPrice = price, IsActive = true));
        } else if (found.UnitPrice != price || found.IsActive != true) {
            found.UnitPrice = price;
            found.IsActive = true;
            toUpdate.add(found);
        }
    }
    if (pass == 0 && !toInsert.isEmpty()) { insert toInsert; toInsert = new List<PricebookEntry>(); }
}
if (!toInsert.isEmpty()) { insert toInsert; }
if (!toUpdate.isEmpty()) { update toUpdate; }

// 4. price the bookings that already exist
List<Opportunity> bookings = [
    SELECT Id, Name, Event__c, Seat_Count__c, Attendee__c, CloseDate
    FROM Opportunity
    WHERE Event__c != null AND Registration_Status__c IN ('Confirmed', 'Approved', 'Pending Approval')
];
Integer priced = EventPricing.priceBookings(bookings);

System.debug('D4 priceBook=' + book.Id + ' eventsWithoutPrice=' + unpriced
    + ' bookingsPriced=' + priced + ' of ' + bookings.size()
    + ' quotes=' + [SELECT COUNT() FROM Quote]);
