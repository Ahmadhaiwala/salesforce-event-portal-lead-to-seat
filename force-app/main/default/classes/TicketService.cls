// The ticket for a confirmed booking: an Order with one Order Product (the event, quantity = seats, the price the
// guest was quoted), activated. The Order is linked to the booking (Opportunity) and carries its registration
// reference as the PO Number, so the back office can find a ticket by the number the guest was given.
//
// Only bookings with a price get an Order: it is built from the booking's Opportunity Product, and a free event
// has none. A booking that already has an Order is skipped, so running this twice does nothing the second time.
// Never throws: a ticket problem must not undo a booking that has already been saved; problems go to the debug log.
//
// Used by RegistrationHandler (seats confirmed on the spot) and by the Opportunity VIP Outcome flow (a special
// request that was approved). "without sharing" and API 62.0 for the same guest-user reasons as the other classes.
public without sharing class TicketService {

    // Returns how many Orders were made and activated.
    public static Integer issue(Set<Id> bookingIds) {
        if (bookingIds == null || bookingIds.isEmpty()) {
            return 0;
        }
        Set<Id> hasOrder = new Set<Id>();
        for (Order o : [SELECT OpportunityId FROM Order WHERE OpportunityId IN :bookingIds]) {
            hasOrder.add(o.OpportunityId);
        }
        List<Opportunity> bookings = new List<Opportunity>();
        for (Opportunity o : [
            SELECT Id, Name, AccountId, Pricebook2Id, Registration_Ref__c,
                   (SELECT PricebookEntryId, Quantity, UnitPrice FROM OpportunityLineItems)
            FROM Opportunity WHERE Id IN :bookingIds
        ]) {
            if (!hasOrder.contains(o.Id) && o.AccountId != null && o.Pricebook2Id != null && !o.OpportunityLineItems.isEmpty()) {
                bookings.add(o);
            }
        }
        if (bookings.isEmpty()) {
            return 0;
        }

        List<Order> orders = new List<Order>();
        for (Opportunity o : bookings) {
            orders.add(new Order(
                Name = ('Ticket - ' + o.Name).left(80),
                AccountId = o.AccountId,
                OpportunityId = o.Id,
                Pricebook2Id = o.Pricebook2Id,
                EffectiveDate = Date.today(),
                Status = 'Draft',
                PoNumber = o.Registration_Ref__c
            ));
        }
        List<Database.SaveResult> orderResults = Database.insert(orders, false);

        List<OrderItem> items = new List<OrderItem>();
        List<Order> made = new List<Order>();
        for (Integer i = 0; i < orderResults.size(); i++) {
            if (!orderResults[i].isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'TicketService: could not create the order for ' + bookings[i].Id + ': ' + orderResults[i].getErrors()[0].getMessage());
                continue;
            }
            made.add(orders[i]);
            for (OpportunityLineItem li : bookings[i].OpportunityLineItems) {
                items.add(new OrderItem(
                    OrderId = orders[i].Id,
                    PricebookEntryId = li.PricebookEntryId,
                    Quantity = li.Quantity,
                    UnitPrice = li.UnitPrice
                ));
            }
        }
        if (made.isEmpty()) {
            return 0;
        }
        for (Database.SaveResult r : Database.insert(items, false)) {
            if (!r.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'TicketService: could not add the seats to an order: ' + r.getErrors()[0].getMessage());
            }
        }

        // an Order can only be activated once it has its products
        Integer activated = 0;
        List<Order> toActivate = new List<Order>();
        for (Order o : made) {
            toActivate.add(new Order(Id = o.Id, Status = 'Activated'));
        }
        for (Database.SaveResult r : Database.update(toActivate, false)) {
            if (r.isSuccess()) {
                activated++;
            } else {
                System.debug(LoggingLevel.ERROR, 'TicketService: could not activate an order: ' + r.getErrors()[0].getMessage());
            }
        }
        return activated;
    }

    // The flow action "Issue Ticket (Order)", used after a special request is approved.
    @InvocableMethod(label='Issue Ticket (Order)'
        description='Creates and activates the Order (the ticket) for an event booking that has a price. Does nothing for free events or bookings that already have an Order.')
    public static void issueFromFlow(List<Id> bookingIds) {
        issue(new Set<Id>(bookingIds));
    }
}
