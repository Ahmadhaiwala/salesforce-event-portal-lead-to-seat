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
        @AuraEnabled public Boolean hasVenue;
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
            SELECT Id, Name, Start_Date__c, Max_Seats__c, Remaining_Seats__c, Allow_Special_Requests__c, Venue__c,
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
        o.hasVenue = e.Venue__c != null;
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

    // ---------- seat map for the "choose your seats" step ----------
    public class SeatItem {
        @AuraEnabled public Id id;
        @AuraEnabled public String label;
        @AuraEnabled public String row;
        @AuraEnabled public Integer num;
        @AuraEnabled public Boolean taken;
    }

    public class SectionMap {
        @AuraEnabled public String name;
        @AuraEnabled public List<SeatItem> seats = new List<SeatItem>();
    }

    public class SeatMap {
        @AuraEnabled public String venueName;
        @AuraEnabled public Integer maxPerTicket;
        @AuraEnabled public List<SectionMap> sections = new List<SectionMap>();
    }

    // Not cacheable: a seat can be taken at any moment, so the map is read fresh every time.
    @AuraEnabled
    public static SeatMap getSeatMap(Id eventId) {
        List<Event__c> evs = [SELECT Id, Venue__c, Venue__r.Name FROM Event__c WHERE Id = :eventId];
        SeatMap seatMap = new SeatMap();
        seatMap.maxPerTicket = RegistrationHandler.MAX_SEATS_PER_TICKET;
        if (evs.isEmpty() || evs[0].Venue__c == null) {
            return seatMap;
        }
        seatMap.venueName = evs[0].Venue__r.Name;
        Set<Id> takenIds = new Set<Id>();
        for (Registration_Seat__c rs : [SELECT Seat__c FROM Registration_Seat__c WHERE Event__c = :eventId]) {
            takenIds.add(rs.Seat__c);
        }
        Map<Id, SectionMap> byId = new Map<Id, SectionMap>();
        for (Venue_Section__c sec : [
            SELECT Id, Name FROM Venue_Section__c WHERE Venue__c = :evs[0].Venue__c
            ORDER BY Sort_Order__c ASC NULLS LAST, Name ASC
        ]) {
            SectionMap sm = new SectionMap();
            sm.name = sec.Name;
            byId.put(sec.Id, sm);
            seatMap.sections.add(sm);
        }
        for (Seat__c st : [
            SELECT Id, Name, Row__c, Number__c, Venue_Section__c FROM Seat__c
            WHERE Venue__c = :evs[0].Venue__c
            ORDER BY Venue_Section__c, Row__c ASC, Number__c ASC
        ]) {
            SeatItem it = new SeatItem();
            it.id = st.Id;
            it.label = st.Name;
            it.row = st.Row__c;
            it.num = st.Number__c == null ? 0 : Integer.valueOf(st.Number__c);
            it.taken = takenIds.contains(st.Id);
            byId.get(st.Venue_Section__c).seats.add(it);
        }
        return seatMap;
    }
}