@IsTest
private class EventTicketPriceSyncTest {

    @TestSetup
    static void priceBook() {
        insert new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true);
    }

    private static Product2 event(String type, Decimal price) {
        Product2 ev = new Product2(Name = 'Priced Event', IsActive = true, Max_Seats__c = 10, Status__c = 'Open',
            Start_Date__c = Datetime.now().addDays(30), Ticket_Type__c = type, Ticket_Price__c = price);
        insert ev;
        return ev;
    }

    private static List<PricebookEntry> entries(Id eventId) {
        return [SELECT UnitPrice, IsActive, Pricebook2.Name FROM PricebookEntry WHERE Product2Id = :eventId];
    }

    private static PricebookEntry ticket(Id eventId) {
        return EventPricing.entriesFor(new Set<Id>{ eventId }).get(eventId);
    }

    @IsTest
    static void paidEventGetsAPrice() {
        Product2 ev = event('Paid', 100);
        Assert.areEqual(2, entries(ev.Id).size(), 'standard and Event Tickets');
        Assert.areEqual(100, ticket(ev.Id).UnitPrice);
    }

    @IsTest
    static void changingThePriceUpdatesIt() {
        Product2 ev = event('Paid', 100);
        ev.Ticket_Price__c = 150;
        update ev;
        Assert.areEqual(2, entries(ev.Id).size(), 'updated, not added again');
        Assert.areEqual(150, ticket(ev.Id).UnitPrice);
    }

    @IsTest
    static void freeSwitchesThePriceOffAndPaidBringsItBack() {
        Product2 ev = event('Paid', 100);
        ev.Ticket_Type__c = 'Free';
        update ev;
        Assert.isNull(ticket(ev.Id), 'a free event has no ticket price');
        ev.Ticket_Type__c = 'Paid';
        update ev;
        Assert.areEqual(100, ticket(ev.Id).UnitPrice);
    }

    @IsTest
    static void freeAndUnsetEventsGetNothing() {
        Assert.areEqual(0, entries(event('Free', null).Id).size());
        Assert.areEqual(0, entries(event(null, null).Id).size());
    }

    @IsTest
    static void paidWithoutAPriceIsRefused() {
        try {
            event('Paid', null);
            Assert.fail('should not save');
        } catch (DmlException e) {
            Assert.isTrue(e.getMessage().contains('needs a ticket price'));
        }
    }
}
