// "My tickets": a visitor checks their bookings (status, seats, what they paid) without logging in.
//
// FOR NOW a visitor sees every booking made with the email they give. Nothing proves the email is theirs, so anyone
// who knows an address could read that person's bookings (name, event, seats, payment status). When email
// verification is added, add the check in findByEmail before the query (e.g. a code sent to that address).
// The visit pass from the security check is needed, like for booking, so a script cannot try addresses in bulk.
// "without sharing" and API 62.0 for the same guest-user reasons as RegistrationHandler.
public without sharing class TicketLookup {

    // the newest bookings only, so one address cannot pull an unbounded list
    public static final Integer MAX_TICKETS = 25;

    public class Ticket {
        @AuraEnabled public String ref;
        @AuraEnabled public String eventName;
        @AuraEnabled public Datetime eventStart;
        // Open, Closed or Cancelled: the page shows a Completed or Cancelled banner from this and the start time
        @AuraEnabled public String eventStatus;
        @AuraEnabled public String venue;
        @AuraEnabled public String attendeeName;
        @AuraEnabled public Integer seats;
        // Registration Status: Confirmed, Pending Approval, Approved, Rejected, Interest List
        @AuraEnabled public String status;
        // Payment Status: Unpaid, Paid, Refunded
        @AuraEnabled public String paymentStatus;
        // what the seats cost in total; null when free
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Datetime bookedOn;
        @AuraEnabled public Datetime paidOn;
        // true when this booking waits for payment and can be paid on the page now (an approved request that is unpaid)
        @AuraEnabled public Boolean payable;
        // the full names of the guests on this booking (the booker is not in this list); empty when there are none
        @AuraEnabled public List<String> guests;
    }

    @AuraEnabled
    public static List<Ticket> findByEmail(String email, String visitPass) {
        String problem = TurnstileVerifier.checkVisit(visitPass);
        if (problem != null) {
            throw fail(problem);
        }
        return find(email);
    }

    // Pay for an approved request from My tickets. Needs the visit pass like the lookup; the email must own the ticket.
    // Returns what the page needs to open the payment window (see PaymentService.createPaymentForBooking).
    @AuraEnabled
    public static PaymentService.PaymentStart startPayment(String email, String ref, String visitPass) {
        try {
            String problem = TurnstileVerifier.checkVisit(visitPass);
            if (problem != null) {
                throw fail(problem);
            }
            return PaymentService.createPaymentForBooking(email, ref);
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw fail(e.getMessage());
        }
    }

    // The bookings made with this email, newest first. Abandoned payments are not bookings and are left out.
    public static List<Ticket> find(String email) {
        List<Ticket> out = new List<Ticket>();
        if (String.isBlank(email)) {
            return out;
        }
        String wanted = email.trim().toLowerCase();
        List<Opportunity> mine = [
            SELECT Id, Registration_Ref__c, Registration_Status__c, Payment_Status__c, Seat_Count__c, Amount, CreatedDate,
                   Event__r.Name, Event__r.Start_Date__c, Event__r.Status__c, Event__r.Venue__r.Name, Event__r.Venue__r.City__c,
                   Attendee__r.FirstName, Attendee__r.LastName
            FROM Opportunity
            WHERE Attendee__r.Email = :wanted
              AND Registration_Status__c != 'Abandoned'
            ORDER BY CreatedDate DESC
            LIMIT :MAX_TICKETS
        ];
        // when they paid (the payment that became this booking)
        Map<Id, Datetime> paidOn = new Map<Id, Datetime>();
        for (Payment__c p : [
            SELECT Opportunity__c, Paid_On__c FROM Payment__c
            WHERE Opportunity__c IN :mine AND Status__c = 'Booked' AND Paid_On__c != null
            ORDER BY Paid_On__c
        ]) {
            paidOn.put(p.Opportunity__c, p.Paid_On__c);
        }
        Map<Id, List<String>> guestsOf = new Map<Id, List<String>>();
        for (Booking_Guest__c g : [
            SELECT Opportunity__c, First_Name__c, Last_Name__c FROM Booking_Guest__c
            WHERE Opportunity__c IN :mine ORDER BY CreatedDate
        ]) {
            if (!guestsOf.containsKey(g.Opportunity__c)) {
                guestsOf.put(g.Opportunity__c, new List<String>());
            }
            guestsOf.get(g.Opportunity__c).add(((g.First_Name__c == null ? '' : g.First_Name__c + ' ') + g.Last_Name__c).trim());
        }
        Boolean paymentsOn = PaymentService.config().enabled;
        for (Opportunity o : mine) {
            Ticket t = new Ticket();
            t.ref = o.Registration_Ref__c;
            t.eventName = o.Event__r == null ? null : o.Event__r.Name;
            t.eventStart = o.Event__r == null ? null : o.Event__r.Start_Date__c;
            t.eventStatus = o.Event__r == null ? null : o.Event__r.Status__c;
            if (o.Event__r != null && o.Event__r.Venue__r != null) {
                t.venue = (o.Event__r.Venue__r.Name + (String.isBlank(o.Event__r.Venue__r.City__c) ? '' : ', ' + o.Event__r.Venue__r.City__c));
            }
            t.attendeeName = ((o.Attendee__r.FirstName == null ? '' : o.Attendee__r.FirstName) + ' ' + o.Attendee__r.LastName).trim();
            t.seats = o.Seat_Count__c == null ? null : Integer.valueOf(o.Seat_Count__c);
            t.status = o.Registration_Status__c;
            t.paymentStatus = o.Payment_Status__c;
            t.amount = o.Amount != null && o.Amount > 0 ? o.Amount : null;
            t.bookedOn = o.CreatedDate;
            t.paidOn = paidOn.get(o.Id);
            t.guests = guestsOf.containsKey(o.Id) ? guestsOf.get(o.Id) : new List<String>();
            t.payable = paymentsOn && o.Registration_Status__c == 'Approved' && o.Payment_Status__c != 'Paid'
                && o.Amount != null && o.Amount > 0 && o.Event__r != null && o.Event__r.Status__c != 'Cancelled'
                && (o.Event__r.Start_Date__c == null || o.Event__r.Start_Date__c > Datetime.now());
            out.add(t);
        }
        return out;
    }

    private static AuraHandledException fail(String msg) {
        AuraHandledException e = new AuraHandledException(msg);
        e.setMessage(msg);
        return e;
    }
}
