// Sends the designed emails (EmailTemplates) for a booking. The flows call this instead of writing the mail text
// themselves: they pass the booking and which mail it is, and this class reads the booking, builds the mail and
// hands it to EmailRelay (the Gmail relay when it is on, otherwise straight from Salesforce).
//
//   BOOKED     seat confirmed on the spot       APPROVED   special request approved, nothing to pay
//   REJECTED   special request turned down      REMINDER   the event is tomorrow
//
// The two mails that depend on a payment (pay request, payment received) are built by ApprovalPayment, which
// uses data() and deliver() from here.
public without sharing class BookingEmails {

    public class Request {
        @InvocableVariable(label='Booking' required=true)
        public Id bookingId;
        @InvocableVariable(label='Kind' required=true description='BOOKED, APPROVED, REJECTED or REMINDER')
        public String kind;
    }

    @InvocableMethod(label='Send booking email (designed)'
        description='Builds the designed email for a booking and sends it to the attendee. Kind is BOOKED, APPROVED, REJECTED or REMINDER.')
    public static void send(List<Request> requests) {
        Set<Id> ids = new Set<Id>();
        for (Request r : requests) {
            if (r != null && r.bookingId != null) {
                ids.add(r.bookingId);
            }
        }
        Map<Id, Opportunity> bookings = load(ids);
        List<EmailRelay.Request> out = new List<EmailRelay.Request>();
        for (Request r : requests) {
            if (r == null || !bookings.containsKey(r.bookingId)) {
                continue;
            }
            Opportunity o = bookings.get(r.bookingId);
            if (String.isBlank(o.Attendee__r.Email)) {
                continue;
            }
            EmailTemplates.Built built = build(r.kind, data(o));
            if (built != null) {
                out.add(toRequest(o.Attendee__r.Email, built));
            }
        }
        if (!out.isEmpty()) {
            EmailRelay.send(out);
        }
        // Approvals and reminders go to the guests too. A new booking's mail is NOT sent here: the booking flow runs
        // before the guests exist, so RegistrationHandler sends those itself (sendToGuests).
        Map<String, Set<Id>> guestMails = new Map<String, Set<Id>>();
        for (Request r : requests) {
            String k = r == null || r.kind == null ? '' : r.kind.trim().toUpperCase();
            if (r != null && r.bookingId != null && (k == 'APPROVED' || k == 'REMINDER')) {
                if (!guestMails.containsKey(k)) {
                    guestMails.put(k, new Set<Id>());
                }
                guestMails.get(k).add(r.bookingId);
            }
        }
        for (String k : guestMails.keySet()) {
            sendToGuests(guestMails.get(k), k);
        }
    }

    // The same mail, once for each guest on these bookings, written to that guest: their name, their own email,
    // one seat, and the booking's reference (the guest shows it at the door with the booker). Guests never see a price.
    public static void sendToGuests(Set<Id> bookingIds, String kind) {
        if (bookingIds == null || bookingIds.isEmpty()) {
            return;
        }
        Map<Id, Opportunity> bookings = load(bookingIds);
        List<EmailRelay.Request> out = new List<EmailRelay.Request>();
        for (Booking_Guest__c g : [
            SELECT Opportunity__c, First_Name__c, Last_Name__c, Email__c FROM Booking_Guest__c
            WHERE Opportunity__c IN :bookingIds ORDER BY CreatedDate
        ]) {
            Opportunity o = bookings.get(g.Opportunity__c);
            if (o == null || String.isBlank(g.Email__c)) {
                continue;
            }
            EmailTemplates.Data d = data(o);
            d.firstName = g.First_Name__c;
            d.fullName = ((g.First_Name__c == null ? '' : g.First_Name__c + ' ') + g.Last_Name__c).trim();
            d.email = g.Email__c;
            d.seats = 1;
            d.amount = null;
            EmailTemplates.Built built = build(kind, d);
            if (built != null) {
                out.add(toRequest(g.Email__c, built));
            }
        }
        if (!out.isEmpty()) {
            EmailRelay.send(out);
        }
    }

    public static EmailTemplates.Built build(String kind, EmailTemplates.Data d) {
        String k = kind == null ? '' : kind.trim().toUpperCase();
        if (k == 'BOOKED') {
            return EmailTemplates.booked(d);
        } else if (k == 'APPROVED') {
            return EmailTemplates.approved(d);
        } else if (k == 'REJECTED') {
            return EmailTemplates.rejected(d);
        } else if (k == 'REMINDER') {
            return EmailTemplates.reminder(d);
        }
        return null;
    }

    public static Map<Id, Opportunity> load(Set<Id> ids) {
        return new Map<Id, Opportunity>([
            SELECT Id, Amount, Seat_Count__c, Registration_Ref__c, Payment_Status__c,
                   Attendee__r.Email, Attendee__r.FirstName, Attendee__r.Name,
                   Event__r.Name, Event__r.Start_Date__c, Event__r.Tagline__c,
                   Event__r.Venue__r.Name, Event__r.Venue__r.Address__c, Event__r.Venue__r.City__c
            FROM Opportunity WHERE Id IN :ids
        ]);
    }

    public static EmailTemplates.Data data(Opportunity o) {
        EmailTemplates.Data d = new EmailTemplates.Data();
        d.firstName = o.Attendee__r.FirstName;
        d.fullName = o.Attendee__r.Name;
        d.email = o.Attendee__r.Email;
        d.eventName = o.Event__r.Name;
        d.tagline = o.Event__r.Tagline__c;
        d.venueName = o.Event__r.Venue__r.Name;
        d.venueAddress = joinParts(o.Event__r.Venue__r.Address__c, o.Event__r.Venue__r.City__c);
        d.startsAt = o.Event__r.Start_Date__c;
        d.seats = o.Seat_Count__c == null ? 1 : Integer.valueOf(o.Seat_Count__c);
        d.amount = o.Amount;
        d.registrationRef = o.Registration_Ref__c;
        d.paid = o.Payment_Status__c == 'Paid';
        return d;
    }

    public static EmailRelay.Request toRequest(String toAddress, EmailTemplates.Built built) {
        EmailRelay.Request r = new EmailRelay.Request();
        r.toAddress = toAddress;
        r.subject = built.subject;
        r.body = built.text;
        r.htmlBody = built.html;
        return r;
    }

    public static void deliver(String toAddress, EmailTemplates.Built built) {
        EmailRelay.send(new List<EmailRelay.Request>{ toRequest(toAddress, built) });
    }

    private static String joinParts(String a, String b) {
        List<String> parts = new List<String>();
        if (!String.isBlank(a)) {
            parts.add(a);
        }
        if (!String.isBlank(b)) {
            parts.add(b);
        }
        return String.join(parts, ', ');
    }
}
