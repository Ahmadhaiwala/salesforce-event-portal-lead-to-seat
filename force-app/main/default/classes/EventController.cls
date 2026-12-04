// "without sharing" so public site visitors (guest user) can see the event list.
// Safe because the query itself only returns active, Open, upcoming events and a few
// non-sensitive fields (name, date, seats).
// API version is pinned to 62.0: on API 68 Salesforce blocks guest users from
// reading records even in "without sharing" code (tested as the site guest user).
//
// An event is a Product2 (standard Description and DisplayUrl are the description and the image).
public without sharing class EventController {

    public class EventOption {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public Datetime startDate;
        @AuraEnabled public Integer seatsLeft;
        @AuraEnabled public Integer maxSeats;
        @AuraEnabled public String tagline;
        @AuraEnabled public String description;
        @AuraEnabled public String imageUrl;
        @AuraEnabled public Boolean allowSpecial;
        @AuraEnabled public String state;
        @AuraEnabled public String label;
        // Price of one ticket (Event Tickets price book). 0 = free, null = no price set.
        @AuraEnabled public Decimal ticketPrice;
    }

    @AuraEnabled(cacheable=true)
    public static List<EventOption> getOpenEvents(String visitPass) {
        // When the security check is on, only visitors who passed it (and hold a valid pass) get the list.
        if (!TurnstileVerifier.isVisitPassValid(visitPass)) {
            AuraHandledException denied = new AuraHandledException('Please complete the security check to see the events.');
            denied.setMessage('Please complete the security check to see the events.');
            throw denied;
        }
        Datetime nowTs = Datetime.now();
        Datetime limitTs = nowTs.addMonths(4);
        List<Product2> events = [
            SELECT Id, Name, Start_Date__c, Max_Seats__c, Remaining_Seats__c, Allow_Special_Requests__c,
                   Tagline__c, Description, DisplayUrl
            FROM Product2
            WHERE IsActive = true AND Status__c = 'Open' AND Start_Date__c >= :nowTs AND Start_Date__c <= :limitTs
            ORDER BY Start_Date__c ASC
        ];
        Set<Id> eventIds = new Map<Id, Product2>(events).keySet();
        Map<Id, PricebookEntry> prices = EventPricing.entriesFor(eventIds);
        List<EventOption> result = new List<EventOption>();
        for (Product2 e : events) {
            EventOption o = toOption(e);
            o.ticketPrice = prices.containsKey(e.Id) ? prices.get(e.Id).UnitPrice : null;
            result.add(o);
        }
        return result;
    }

    @TestVisible
    private static EventOption toOption(Product2 e) {
        EventOption o = new EventOption();
        o.id = e.Id;
        o.name = e.Name;
        o.startDate = e.Start_Date__c;
        o.maxSeats = e.Max_Seats__c == null ? 0 : Integer.valueOf(e.Max_Seats__c);
        o.seatsLeft = e.Remaining_Seats__c == null ? 0 : Integer.valueOf(e.Remaining_Seats__c);
        o.allowSpecial = e.Allow_Special_Requests__c == true;
        o.tagline = e.Tagline__c;
        o.description = e.Description;
        // only web links are passed on to the page
        o.imageUrl = (e.DisplayUrl != null && e.DisplayUrl.startsWithIgnoreCase('https://')) ? e.DisplayUrl : null;
        if (o.seatsLeft > 0) {
            o.state = 'OPEN';
            o.label = o.seatsLeft + (o.seatsLeft == 1 ? ' seat left' : ' seats left');
        } else if (o.allowSpecial) {
            o.state = 'REQUEST';
            o.label = 'Full - request a spot';
        } else {
            o.state = 'FULL';
            o.label = 'Full';
        }
        return o;
    }
}
