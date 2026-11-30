// Turns a Venue Section (rows x seats per row) into real Seat records.
//   before insert : seat count = rows x seats per row, and a safety cap so one save cannot blow the DML limit
//   before update : rows / seats per row cannot change once seats exist (delete the section and create a new one)
//   after insert  : creates one Seat per place, named <Row letter>-<Number>, e.g. B-7 (rows continue A, B, C... across sections)
public with sharing class VenueSectionHandler {

    private static final String LETTERS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    private static final Integer MAX_SEATS_PER_SAVE = 9000;

    public static void beforeInsert(List<Venue_Section__c> sections) {
        Integer total = 0;
        for (Venue_Section__c s : sections) {
            Integer count = seatCount(s);
            s.Seat_Count__c = count;
            total += count;
        }
        if (total > MAX_SEATS_PER_SAVE) {
            for (Venue_Section__c s : sections) {
                s.addError('Too many seats in one save (' + total + '). Create the sections in smaller batches.');
            }
            return;
        }
        // Rows are lettered A, B, C... continuously across ALL sections of a venue, so a venue can have at most 26 rows.
        Set<Id> venueIds = new Set<Id>();
        for (Venue_Section__c s : sections) {
            venueIds.add(s.Venue__c);
        }
        Map<Id, Integer> rowsByVenue = new Map<Id, Integer>();
        for (Venue_Section__c old : [SELECT Venue__c, Rows__c FROM Venue_Section__c WHERE Venue__c IN :venueIds]) {
            rowsByVenue.put(old.Venue__c, (rowsByVenue.containsKey(old.Venue__c) ? rowsByVenue.get(old.Venue__c) : 0) + Integer.valueOf(old.Rows__c));
        }
        for (Venue_Section__c s : sections) {
            Integer used = rowsByVenue.containsKey(s.Venue__c) ? rowsByVenue.get(s.Venue__c) : 0;
            Integer rows = s.Rows__c == null ? 0 : Integer.valueOf(s.Rows__c);
            if (used + rows > LETTERS.length()) {
                s.addError('A venue can have at most ' + LETTERS.length() + ' rows in total (A to Z). This venue already has ' + used + '.');
            }
            rowsByVenue.put(s.Venue__c, used + rows);
        }
    }

    public static void beforeUpdate(List<Venue_Section__c> sections, Map<Id, Venue_Section__c> oldMap) {
        for (Venue_Section__c s : sections) {
            Venue_Section__c old = oldMap.get(s.Id);
            if (s.Rows__c != old.Rows__c || s.Seats_Per_Row__c != old.Seats_Per_Row__c) {
                s.addError('Rows and seats per row cannot be changed after the section is created. Delete the section and create a new one.');
            }
        }
    }

    // Seats are named by row and number only (A-1, A-2 ... B-1), so visitors never see section names.
    // Row letters continue from where the venue's earlier sections stopped.
    public static void afterInsert(List<Venue_Section__c> sections) {
        Set<Id> newIds = new Set<Id>();
        Set<Id> venueIds = new Set<Id>();
        for (Venue_Section__c s : sections) {
            newIds.add(s.Id);
            venueIds.add(s.Venue__c);
        }
        Map<Id, Integer> offset = new Map<Id, Integer>();
        for (Venue_Section__c old : [SELECT Venue__c, Rows__c FROM Venue_Section__c WHERE Venue__c IN :venueIds AND Id NOT IN :newIds]) {
            offset.put(old.Venue__c, (offset.containsKey(old.Venue__c) ? offset.get(old.Venue__c) : 0) + Integer.valueOf(old.Rows__c));
        }
        List<Seat__c> seats = new List<Seat__c>();
        for (Venue_Section__c s : sections) {
            Integer start = offset.containsKey(s.Venue__c) ? offset.get(s.Venue__c) : 0;
            Integer rows = Integer.valueOf(s.Rows__c);
            Integer perRow = Integer.valueOf(s.Seats_Per_Row__c);
            for (Integer r = 0; r < rows; r++) {
                String letter = LETTERS.substring(start + r, start + r + 1);
                for (Integer n = 1; n <= perRow; n++) {
                    seats.add(new Seat__c(
                        Name = letter + '-' + n,
                        Venue_Section__c = s.Id,
                        Venue__c = s.Venue__c,
                        Row__c = letter,
                        Number__c = n
                    ));
                }
            }
            offset.put(s.Venue__c, start + rows);
        }
        if (!seats.isEmpty()) {
            insert seats;
        }
    }

    private static Integer seatCount(Venue_Section__c s) {
        if (s.Rows__c == null || s.Seats_Per_Row__c == null) {
            return 0;
        }
        return Integer.valueOf(s.Rows__c) * Integer.valueOf(s.Seats_Per_Row__c);
    }
}
