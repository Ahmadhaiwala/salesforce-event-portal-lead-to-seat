/**
 * Tests for ticket prices and quotes: the Event Tickets price book, the ticket line and Quote that a booking
 * gets from EventPricing, and the price the event list shows.
 */
@IsTest
private class EventPricingTest {

    @TestSetup
    static void setup() {
        Pricebook2 book = new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true);
        insert book;

        List<Product2> events = new List<Product2>{
            new Product2(Name = 'Priced Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Free Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'No Price Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Full Special Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 1, Status__c = 'Open', Allow_Special_Requests__c = true),
            new Product2(Name = 'Full No Special Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 1, Status__c = 'Open', Allow_Special_Requests__c = false)
        };
        insert events;

        // a product needs a Standard Price Book entry before any other price book can price it
        Id standardId = Test.getStandardPricebookId();
        Map<String, Decimal> prices = new Map<String, Decimal>{
            'Priced Event' => 49.50, 'Free Event' => 0, 'Full Special Event' => 100, 'Full No Special Event' => 100
        };
        List<PricebookEntry> entries = new List<PricebookEntry>();
        for (Product2 ev : events) {
            if (prices.containsKey(ev.Name)) {
                entries.add(new PricebookEntry(Pricebook2Id = standardId, Product2Id = ev.Id, UnitPrice = prices.get(ev.Name), IsActive = true));
            }
        }
        insert entries;
        List<PricebookEntry> bookEntries = new List<PricebookEntry>();
        for (Product2 ev : events) {
            if (prices.containsKey(ev.Name)) {
                bookEntries.add(new PricebookEntry(Pricebook2Id = book.Id, Product2Id = ev.Id, UnitPrice = prices.get(ev.Name), IsActive = true));
            }
        }
        insert bookEntries;
    }

    private static Id eventId(String name) {
        return [SELECT Id FROM Product2 WHERE Name = :name].Id;
    }

    private static RegistrationHandler.RegistrationResult register(String eventName, String email, Integer seats) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Pat';
        i.lastName = 'Payer';
        i.email = email;
        i.eventId = eventId(eventName);
        i.seatCount = seats;
        return RegistrationHandler.registerCandidate(i);
    }

    @IsTest
    static void bookingGetsATicketLineAndAQuote() {
        RegistrationHandler.RegistrationResult r = register('Priced Event', 'pat1@price.test', 3);
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(148.50, r.totalPrice, 'the page is told the total');

        Opportunity opp = [SELECT Amount, Pricebook2.Name FROM Opportunity WHERE Id = :r.opportunityId];
        Assert.areEqual(EventPricing.PRICEBOOK_NAME, opp.Pricebook2.Name);
        Assert.areEqual(148.50, opp.Amount, 'amount = 3 seats x 49.50');

        List<OpportunityLineItem> lines = [SELECT Quantity, UnitPrice, Product2Id FROM OpportunityLineItem WHERE OpportunityId = :r.opportunityId];
        Assert.areEqual(1, lines.size());
        Assert.areEqual(3, lines[0].Quantity);
        Assert.areEqual(49.50, lines[0].UnitPrice);
        Assert.areEqual(eventId('Priced Event'), lines[0].Product2Id);

        List<Quote> quotes = [SELECT Email, ContactId, TotalPrice, Pricebook2.Name, (SELECT Quantity, UnitPrice FROM QuoteLineItems)
                              FROM Quote WHERE OpportunityId = :r.opportunityId];
        Assert.areEqual(1, quotes.size());
        Assert.areEqual('pat1@price.test', quotes[0].Email);
        Assert.areEqual(r.contactId, quotes[0].ContactId);
        Assert.areEqual(148.50, quotes[0].TotalPrice);
        Assert.areEqual(1, quotes[0].QuoteLineItems.size());
        Assert.areEqual(3, quotes[0].QuoteLineItems[0].Quantity);
    }

    @IsTest
    static void bookingStillTakesItsSeatsWhenPriced() {
        register('Priced Event', 'pat2@price.test', 4);
        Assert.areEqual(6, [SELECT Remaining_Seats__c FROM Product2 WHERE Name = 'Priced Event'].Remaining_Seats__c);
    }

    @IsTest
    static void freeEventGetsNoLineAndNoQuote() {
        RegistrationHandler.RegistrationResult r = register('Free Event', 'pat3@price.test', 2);
        Assert.areEqual('BOOKED', r.outcome);
        Assert.isNull(r.totalPrice, 'free: no total to show');
        Assert.areEqual(0, [SELECT COUNT() FROM OpportunityLineItem WHERE OpportunityId = :r.opportunityId]);
        Assert.areEqual(0, [SELECT COUNT() FROM Quote WHERE OpportunityId = :r.opportunityId]);
    }

    @IsTest
    static void eventWithoutAPriceIsBookedAsBefore() {
        RegistrationHandler.RegistrationResult r = register('No Price Event', 'pat4@price.test', 1);
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(0, [SELECT COUNT() FROM OpportunityLineItem WHERE OpportunityId = :r.opportunityId]);
        Assert.areEqual(0, [SELECT COUNT() FROM Quote WHERE OpportunityId = :r.opportunityId]);
    }

    @IsTest
    static void pendingSpecialRequestIsPricedToo() {
        register('Full Special Event', 'first@price.test', 1);   // takes the only seat
        RegistrationHandler.RegistrationResult r = register('Full Special Event', 'pat5@price.test', 2);
        Assert.areEqual('PENDING', r.outcome);
        Assert.areEqual(200, r.totalPrice);
        Assert.areEqual(200, [SELECT Amount FROM Opportunity WHERE Id = :r.opportunityId].Amount);
        Assert.areEqual(1, [SELECT COUNT() FROM Quote WHERE OpportunityId = :r.opportunityId]);
    }

    @IsTest
    static void interestListEntryIsNotPriced() {
        register('Full No Special Event', 'first2@price.test', 1);   // takes the only seat
        RegistrationHandler.RegistrationResult r = register('Full No Special Event', 'pat6@price.test', 1);
        Assert.areEqual('FULL', r.outcome);
        Assert.areEqual(0, [SELECT COUNT() FROM OpportunityLineItem WHERE Opportunity.Registration_Status__c = 'Interest List']);
        Assert.areEqual(0, [SELECT COUNT() FROM Quote WHERE Opportunity.Registration_Status__c = 'Interest List']);
    }

    @IsTest
    static void pricingTwiceDoesNotDoubleUp() {
        RegistrationHandler.RegistrationResult r = register('Priced Event', 'pat7@price.test', 1);
        List<Opportunity> bookings = [SELECT Id, Name, Event__c, Seat_Count__c, Attendee__c, CloseDate FROM Opportunity WHERE Id = :r.opportunityId];
        Assert.areEqual(0, EventPricing.priceBookings(bookings), 'already priced: nothing more is added');
        Assert.areEqual(1, [SELECT COUNT() FROM OpportunityLineItem WHERE OpportunityId = :r.opportunityId]);
        Assert.areEqual(1, [SELECT COUNT() FROM Quote WHERE OpportunityId = :r.opportunityId]);
    }

    @IsTest
    static void aBookingMadeBeforePricesExistCanBePricedLater() {
        Contact c = new Contact(FirstName = 'Late', LastName = 'Comer', Email = 'late@price.test');
        insert c;
        Opportunity opp = new Opportunity(Name = 'Late booking', StageName = 'Closed Won', CloseDate = Date.today().addDays(10),
            Event__c = eventId('Priced Event'), Attendee__c = c.Id, Seat_Count__c = 2, Registration_Status__c = 'Confirmed');
        insert opp;
        Assert.areEqual(0, [SELECT COUNT() FROM Quote WHERE OpportunityId = :opp.Id]);

        Assert.areEqual(1, EventPricing.priceBookings(new List<Opportunity>{ opp }));
        Assert.areEqual(99, [SELECT TotalPrice FROM Quote WHERE OpportunityId = :opp.Id].TotalPrice);
    }

    @IsTest
    static void eventListShowsTheTicketPrice() {
        Map<String, Decimal> priceOf = new Map<String, Decimal>();
        for (EventController.EventOption o : EventController.getOpenEvents(null)) {
            priceOf.put(o.name, o.ticketPrice);
        }
        Assert.areEqual(49.50, priceOf.get('Priced Event'));
        Assert.areEqual(0, priceOf.get('Free Event'));
        Assert.isTrue(priceOf.containsKey('No Price Event'));
        Assert.isNull(priceOf.get('No Price Event'), 'no price set: the page shows no price');
    }

    @IsTest
    static void entriesForIgnoresAnotherPriceBook() {
        Pricebook2 other = new Pricebook2(Name = 'Some Other Book', IsActive = true);
        insert other;
        Id noPrice = eventId('No Price Event');
        insert new PricebookEntry[] {
            new PricebookEntry(Pricebook2Id = Test.getStandardPricebookId(), Product2Id = noPrice, UnitPrice = 5, IsActive = true)
        };
        insert new PricebookEntry(Pricebook2Id = other.Id, Product2Id = noPrice, UnitPrice = 5, IsActive = true);
        Assert.isFalse(EventPricing.entriesFor(new Set<Id>{ noPrice }).containsKey(noPrice));
        Assert.isTrue(EventPricing.entriesFor(new Set<Id>{ eventId('Priced Event') }).containsKey(eventId('Priced Event')));
        Assert.isTrue(EventPricing.entriesFor(null).isEmpty());
    }
}
