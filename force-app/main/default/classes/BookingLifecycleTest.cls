/**
 * Tests for the booking lifecycle: the stages a booking moves through, the ticket (an activated Order), Seats Sold,
 * and the Early Bird price book.
 */
@IsTest
private class BookingLifecycleTest {

    @TestSetup
    static void setup() {
        Pricebook2 tickets = new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true);
        Pricebook2 early = new Pricebook2(Name = EventPricing.EARLY_BIRD_NAME, IsActive = true);
        insert new List<Pricebook2>{ tickets, early };

        List<Product2> events = new List<Product2>{
            new Product2(Name = 'Soon Event', IsActive = true, Start_Date__c = Datetime.now().addDays(5), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Far Event', IsActive = true, Start_Date__c = Datetime.now().addDays(40), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'No Early Event', IsActive = true, Start_Date__c = Datetime.now().addDays(40), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Free Event', IsActive = true, Start_Date__c = Datetime.now().addDays(40), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false)
        };
        insert events;

        Id standardId = Test.getStandardPricebookId();
        Map<String, Decimal> price = new Map<String, Decimal>{ 'Soon Event' => 100, 'Far Event' => 100, 'No Early Event' => 100, 'Free Event' => 0 };
        List<PricebookEntry> standard = new List<PricebookEntry>();
        for (Product2 ev : events) {
            standard.add(new PricebookEntry(Pricebook2Id = standardId, Product2Id = ev.Id, UnitPrice = price.get(ev.Name), IsActive = true));
        }
        insert standard;

        List<PricebookEntry> books = new List<PricebookEntry>();
        for (Product2 ev : events) {
            books.add(new PricebookEntry(Pricebook2Id = tickets.Id, Product2Id = ev.Id, UnitPrice = price.get(ev.Name), IsActive = true));
        }
        // Early Bird: 80 for the two events that have one
        for (Product2 ev : events) {
            if (ev.Name == 'Soon Event' || ev.Name == 'Far Event') {
                books.add(new PricebookEntry(Pricebook2Id = early.Id, Product2Id = ev.Id, UnitPrice = 80, IsActive = true));
            }
        }
        insert books;
    }

    private static Id eventId(String name) {
        return [SELECT Id FROM Product2 WHERE Name = :name].Id;
    }

    private static RegistrationHandler.CandidateInput form(String eventName, String email, Integer seats) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Pat';
        i.lastName = 'Booker';
        i.email = email;
        i.eventId = eventId(eventName);
        i.seatCount = seats;
        return i;
    }

    // ---------- stages ----------
    @IsTest
    static void aPricedBookingWithoutOnlinePaymentIsClosedWonAndGetsATicket() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(form('No Early Event', 'a@life.test', 2));
        Assert.areEqual('BOOKED', r.outcome);

        Opportunity o = [SELECT StageName, Registration_Ref__c FROM Opportunity WHERE Id = :r.opportunityId];
        Assert.areEqual('Closed Won', o.StageName);

        List<Order> orders = [SELECT Status, PoNumber, TotalAmount, OpportunityId, (SELECT Quantity, UnitPrice FROM OrderItems) FROM Order];
        Assert.areEqual(1, orders.size(), 'one ticket');
        Assert.areEqual('Activated', orders[0].Status);
        Assert.areEqual(o.Registration_Ref__c, orders[0].PoNumber, 'the ticket carries the registration number');
        Assert.areEqual(r.opportunityId, orders[0].OpportunityId);
        Assert.areEqual(200, orders[0].TotalAmount);
        Assert.areEqual(1, orders[0].OrderItems.size());
        Assert.areEqual(2, orders[0].OrderItems[0].Quantity);
        Assert.areEqual(100, orders[0].OrderItems[0].UnitPrice);
    }

    @IsTest
    static void aPaidBookingIsClosedWonPaidWithAnAcceptedQuote() {
        Payment__c paid = new Payment__c(Status__c = 'Paid');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerPaid(form('No Early Event', 'b@life.test', 1), paid);
        Assert.areEqual('BOOKED', r.outcome);

        Opportunity o = [SELECT StageName, Payment_Status__c, IsWon, IsClosed FROM Opportunity WHERE Id = :r.opportunityId];
        Assert.areEqual('Closed Won - Paid', o.StageName);
        Assert.areEqual('Paid', o.Payment_Status__c);
        Assert.isTrue(o.IsWon, 'a paid booking counts as won');
        Assert.isTrue(o.IsClosed);
        Assert.areEqual('Accepted', [SELECT Status FROM Quote WHERE OpportunityId = :r.opportunityId].Status);
        Assert.areEqual(1, [SELECT COUNT() FROM Order WHERE OpportunityId = :r.opportunityId]);
    }

    @IsTest
    static void aFreeEventBookingIsClosedWonWithNoTicketOrder() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(form('Free Event', 'c@life.test', 1));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual('Closed Won', [SELECT StageName FROM Opportunity WHERE Id = :r.opportunityId].StageName);
        Assert.areEqual(0, [SELECT COUNT() FROM Order], 'a free event has no price to put on an order');
    }

    @IsTest
    static void aTicketIsIssuedOnlyOnce() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(form('No Early Event', 'd@life.test', 1));
        Assert.areEqual(0, TicketService.issue(new Set<Id>{ r.opportunityId }), 'it already has its order');
        Assert.areEqual(1, [SELECT COUNT() FROM Order WHERE OpportunityId = :r.opportunityId]);
    }

    // A priced event with no seats left that takes special requests.
    private static Id fullPricedEvent() {
        Product2 e = new Product2(Name = 'Full VIP', IsActive = true, Start_Date__c = Datetime.now().addDays(20), Max_Seats__c = 1,
            Status__c = 'Open', Allow_Special_Requests__c = true);
        insert e;
        update new Product2(Id = e.Id, Remaining_Seats__c = 0);
        insert new PricebookEntry(Pricebook2Id = Test.getStandardPricebookId(), Product2Id = e.Id, UnitPrice = 100, IsActive = true);
        insert new PricebookEntry(Pricebook2Id = [SELECT Id FROM Pricebook2 WHERE Name = :EventPricing.PRICEBOOK_NAME].Id,
            Product2Id = e.Id, UnitPrice = 100, IsActive = true);
        return e.Id;
    }

    @IsTest
    static void aSpecialRequestOnAFullEventWaitsInPendingSpecialApproval() {
        fullPricedEvent();
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(form('Full VIP', 'f@life.test', 2));
        Assert.areEqual('PENDING', r.outcome);
        Opportunity o = [SELECT StageName, IsClosed FROM Opportunity WHERE Id = :r.opportunityId];
        Assert.areEqual('Pending Special Approval', o.StageName);
        Assert.isFalse(o.IsClosed);
        Assert.areEqual(0, [SELECT COUNT() FROM Order WHERE OpportunityId = :r.opportunityId], 'no ticket until it is approved');
    }

    @IsTest
    static void theFlowActionIssuesATicketOnceARequestIsApproved() {
        fullPricedEvent();
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(form('Full VIP', 'e@life.test', 2));
        // the approval has decided; the VIP Outcome flow now calls the action
        TicketService.issueFromFlow(new List<Id>{ r.opportunityId });
        List<Order> orders = [SELECT Status, TotalAmount FROM Order WHERE OpportunityId = :r.opportunityId];
        Assert.areEqual(1, orders.size());
        Assert.areEqual('Activated', orders[0].Status);
        Assert.areEqual(200, orders[0].TotalAmount);
    }

    // ---------- seats sold ----------
    @IsTest
    static void seatsSoldIsMaxMinusRemaining() {
        Id id = eventId('Far Event');
        Assert.areEqual(0, [SELECT Seats_Sold__c FROM Product2 WHERE Id = :id].Seats_Sold__c);
        RegistrationHandler.registerCandidate(form('Far Event', 'g@life.test', 3));
        Assert.areEqual(3, [SELECT Seats_Sold__c FROM Product2 WHERE Id = :id].Seats_Sold__c);
    }

    // ---------- Early Bird ----------
    @IsTest
    static void earlyBirdPriceAppliesWhenTheEventIsFarEnoughAway() {
        Map<Id, PricebookEntry> prices = EventPricing.entriesFor(new Set<Id>{ eventId('Far Event') });
        PricebookEntry pbe = prices.get(eventId('Far Event'));
        Assert.areEqual(80, pbe.UnitPrice);
        Assert.isTrue(EventPricing.isEarlyBird(pbe));
    }

    @IsTest
    static void standardPriceAppliesInsideTheEarlyBirdWindow() {
        PricebookEntry pbe = EventPricing.entriesFor(new Set<Id>{ eventId('Soon Event') }).get(eventId('Soon Event'));
        Assert.areEqual(100, pbe.UnitPrice, 'only 5 days away: the early bird is over');
        Assert.isFalse(EventPricing.isEarlyBird(pbe));
    }

    @IsTest
    static void anEventWithoutAnEarlyBirdEntryPaysTheStandardPrice() {
        PricebookEntry pbe = EventPricing.entriesFor(new Set<Id>{ eventId('No Early Event') }).get(eventId('No Early Event'));
        Assert.areEqual(100, pbe.UnitPrice);
        Assert.isFalse(EventPricing.isEarlyBird(pbe));
    }

    @IsTest
    static void anEarlyBirdBookingIsPricedFromTheEarlyBirdBook() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(form('Far Event', 'h@life.test', 2));
        Assert.areEqual(160, r.totalPrice, '2 seats x 80');
        Opportunity o = [SELECT Amount, Pricebook2.Name FROM Opportunity WHERE Id = :r.opportunityId];
        Assert.areEqual(160, o.Amount);
        Assert.areEqual(EventPricing.EARLY_BIRD_NAME, o.Pricebook2.Name);
        Assert.areEqual(EventPricing.EARLY_BIRD_NAME, [SELECT Pricebook2.Name FROM Quote WHERE OpportunityId = :r.opportunityId].Pricebook2.Name);
        Assert.areEqual(160, [SELECT TotalAmount FROM Order WHERE OpportunityId = :r.opportunityId].TotalAmount);
    }
}
