// "without sharing" so public site visitors (guest user) can see the event list.
// Safe because the query itself only returns Open, upcoming events and a few
// non-sensitive fields (name, date, seats).
// API version is pinned to 62.0: on API 68 Salesforce blocks guest users from
// reading records even in "without sharing" code (tested as the site guest user).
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
    }

    @AuraEnabled(cacheable=true)
    public static List<EventOption> getOpenEvents() {
        Datetime nowTs = Datetime.now();
        Datetime limitTs = nowTs.addMonths(4);
        List<Event__c> events = [
            SELECT Id, Name, Start_Date__c, Max_Seats__c, Remaining_Seats__c, Allow_Special_Requests__c,
                   Tagline__c, Description__c, Image_URL__c
            FROM Event__c
            WHERE Status__c = 'Open' AND Start_Date__c >= :nowTs AND Start_Date__c <= :limitTs
            ORDER BY Start_Date__c ASC
        ];
        List<EventOption> result = new List<EventOption>();
        for (Event__c e : events) {
            result.add(toOption(e));
        }
        return result;
    }

    @TestVisible
    private static EventOption toOption(Event__c e) {
        EventOption o = new EventOption();
        o.id = e.Id;
        o.name = e.Name;
        o.startDate = e.Start_Date__c;
        o.maxSeats = e.Max_Seats__c == null ? 0 : Integer.valueOf(e.Max_Seats__c);
        o.seatsLeft = e.Remaining_Seats__c == null ? 0 : Integer.valueOf(e.Remaining_Seats__c);
        o.allowSpecial = e.Allow_Special_Requests__c == true;
        o.tagline = e.Tagline__c;
        o.description = e.Description__c;
        // only web links are passed on to the page
        o.imageUrl = (e.Image_URL__c != null && e.Image_URL__c.startsWithIgnoreCase('https://')) ? e.Image_URL__c : null;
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
