// "without sharing" so the public Experience site (guest user) can find existing
// Contacts/Leads by email and create records. Safe because this class only accepts
// the wizard's fields, validates them itself, and returns only the outcome.
// API version is pinned to 62.0 for the same guest-user reason as EventController.
//
// An event is a Product2 and a booking is an Opportunity (Event__c = the Product2,
// Attendee__c = the Contact). This class only creates the Opportunity in the right shape;
// the Opportunity flows do the rest:
//   Confirmed        -> sit_engine_on_opportunity takes the seats off the event and emails the attendee
//   Pending Approval -> Opportunity_VIP_Prep + Opportunity_VIP_Auto_Submit send it to the approval process
//   Approved/Rejected-> Opportunity_VIP_Outcome (after the approval decides)
// Price: right after the Opportunity is created, EventPricing adds the ticket (event price x seats) and a Quote.
// Stages of a booking: Event Selected -> Quote Sent (a priced event) -> Closed Won - Paid (paid online) or
//   Closed Won (seats confirmed without an online payment). A full event with special requests waits in
//   Pending Special Approval; a rejection or a payment link that ran out is Closed Lost with a Loss Reason.
// Ticket: a confirmed booking with a price gets an activated Order (see TicketService).
public without sharing class RegistrationHandler {

    // Properties need { get; set; } so Salesforce can fill them from the LWC's
    // JSON. Plain fields arrive as null when called from a Lightning component.
    public class CandidateInput {
        @AuraEnabled public String firstName { get; set; }
        @AuraEnabled public String lastName { get; set; }
        @AuraEnabled public String email { get; set; }
        @AuraEnabled public String phone { get; set; }
        @AuraEnabled public String jobTitle { get; set; }
        @AuraEnabled public String qualification { get; set; }
        // 'Individual' or 'Company'. Individual: a personal Account of their own, any company text is ignored.
        // Company: the Account named in "company" (reused if it already exists). Blank (older callers):
        // treated as Company when a company was typed, otherwise Individual.
        @AuraEnabled public String accountType { get; set; }
        @AuraEnabled public String company { get; set; }
        @AuraEnabled public Integer yearsOfExperience { get; set; }
        // The event's Product2 Id.
        @AuraEnabled public Id eventId { get; set; }
        // How many seats the visitor wants (1 to 5). Blank means 1.
        @AuraEnabled public Integer seatCount { get; set; }
        // True when the visitor already has seats for this event and chose to add more. The extra seats are booked
        // as one more booking under their name (with its own reference, price and payment); without this flag a
        // second booking for the same event is refused with the ALREADY answer.
        @AuraEnabled public Boolean addSeats { get; set; }
        // The visit pass the visitor earned from the security check when they opened the site (see TurnstileVerifier).
        // The check is made once per visit; bookings, interest-list requests and payments show the pass.
        @AuraEnabled public String visitPass { get; set; }
        // The other people on a group booking: one per seat that is not the booker's own (seats - 1 on a new
        // booking, every new seat when seats are added to a booking). Sent by the form whenever more than one
        // person is coming. Blank means a caller that sends no names, and then none are saved.
        @AuraEnabled public List<GuestInput> guests { get; set; }
    }

    // One guest on a group booking. Saved as a Booking_Guest__c under the booking.
    public class GuestInput {
        @AuraEnabled public String firstName { get; set; }
        @AuraEnabled public String lastName { get; set; }
        @AuraEnabled public String email { get; set; }
        @AuraEnabled public String phone { get; set; }
    }

    // What the page needs to draw the security check. The site key is public; the secret never leaves Apex.
    public class TurnstileSettings {
        @AuraEnabled public Boolean enabled;
        @AuraEnabled public String siteKey;
    }

    public class RegistrationResult {
        @AuraEnabled public String outcome;
        @AuraEnabled public String registrationName;
        @AuraEnabled public String message;
        @AuraEnabled public Id contactId;
        @AuraEnabled public Id opportunityId;
        @AuraEnabled public Boolean interestRecorded;
        @AuraEnabled public Integer seatCount;
        // What the seats cost in total (seats x ticket price). Null when the event is free or has no price.
        @AuraEnabled public Decimal totalPrice;
        // ALREADY answer: the seats the visitor already holds for this event (all their live bookings together).
        @AuraEnabled public Integer existingSeats;
        // After seats were added to an earlier booking: all the seats they now hold for this event.
        @AuraEnabled public Integer totalSeats;
        // The full names of the guests saved with this booking (empty for a booking with no guests).
        @AuraEnabled public List<String> guestNames;
    }

    public static final Integer MAX_SEATS_PER_TICKET = 5;

    // Registration Status values on the Opportunity.
    private static final String CONFIRMED = 'Confirmed';
    private static final String PENDING = 'Pending Approval';
    private static final String APPROVED = 'Approved';
    private static final String INTEREST = 'Interest List';

    @AuraEnabled(cacheable=true)
    public static TurnstileSettings getTurnstileSettings() {
        TurnstileVerifier.Config c = TurnstileVerifier.config();
        TurnstileSettings s = new TurnstileSettings();
        s.enabled = c.enabled && String.isNotBlank(c.siteKey);
        s.siteKey = s.enabled ? c.siteKey : null;
        return s;
    }

    // The check shown when someone first opens the site. Passing it earns a "visit pass" that the
    // event list asks for (see EventController.getOpenEvents).
    @AuraEnabled
    public static String startVisit(String turnstileToken) {
        try {
            String problem = TurnstileVerifier.check(turnstileToken);
            if (problem != null) {
                throw fail(problem);
            }
            return TurnstileVerifier.makeVisitPass();
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw fail(e.getMessage());
        }
    }

    @AuraEnabled
    public static RegistrationResult registerCandidate(CandidateInput input) {
        try {
            // First, before anything is saved: the visit pass from the security check made when the site was opened.
            String problem = TurnstileVerifier.checkVisit(input == null ? null : input.visitPass);
            if (problem != null) {
                throw fail(problem);
            }
            return process(input);
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw fail(e.getMessage());
        }
    }

    // A booking that has already been paid for (see PaymentService.markPaid). The payment is the proof, so it
    // skips the security check, and it must still find its seats free: if they are gone the answer is SOLD_OUT
    // and the payment is refunded.
    public static RegistrationResult registerPaid(CandidateInput input, Payment__c payment) {
        return process(input, payment);
    }

    private static RegistrationResult process(CandidateInput input) {
        return process(input, null);
    }

    private static RegistrationResult process(CandidateInput input, Payment__c paid) {
        // 1. validate
        if (input == null || String.isBlank(input.firstName) || String.isBlank(input.lastName)
            || String.isBlank(input.email) || input.eventId == null) {
            throw fail('First name, last name, email and event are required.');
        }
        // 2. normalise
        String email = input.email.trim().toLowerCase();
        if (!isValidEmail(email)) {
            throw fail('Enter a valid email address.');
        }

        // 3. lock + read event (a Product2). The lock stays until the transaction ends, so two
        //    people booking the last seats are handled one after the other.
        List<Product2> events = [
            SELECT Id, Name, Start_Date__c, Status__c, IsActive, Remaining_Seats__c, Allow_Special_Requests__c
            FROM Product2 WHERE Id = :input.eventId FOR UPDATE
        ];
        if (events.isEmpty()) {
            throw fail('Event not found.');
        }
        Product2 ev = events[0];
        // 4. event open?
        if (ev.Status__c != 'Open' || ev.IsActive != true) {
            throw fail('This event is no longer open.');
        }
        // 5. decide
        Boolean seatFree = ev.Remaining_Seats__c != null && ev.Remaining_Seats__c > 0;
        Boolean special = ev.Allow_Special_Requests__c == true;

        // 5a. Payments. A paid booking must still find its seats free (they may have gone while the person was paying).
        //     When payments are switched on, seats on an event with a ticket price cannot be booked without paying.
        //     Special requests on a full event are not paid for here: they pay after approval.
        if (paid != null && !seatFree) {
            return soldOut();
        }
        if (paid == null && seatFree && PaymentService.paymentRequired(ev.Id)) {
            throw fail('This event has a ticket price. Please pay to book your seats.');
        }

        // 5b. Full and special requests are OFF: nothing to register. The person joins the interest
        //     list instead (Contact checked first; a Lead only if they are not already a Contact).
        if (!seatFree && !special) {
            if (input.addSeats == true) {
                throw fail('There are no more seats left for ' + ev.Name + '.');
            }
            return recordInterest(input, email, ev);
        }

        // 5c. How many seats: 1 to 5 (blank means 1). There is no seat to pick, only a number.
        //     Seats free: the number must fit in what is left (the event row is locked, so the count is current).
        //     Full event that takes special requests: the number is what the approver is asked for.
        Integer wanted = input.seatCount == null ? 1 : input.seatCount;
        if (wanted < 1 || wanted > MAX_SEATS_PER_TICKET) {
            throw fail('Choose between 1 and ' + MAX_SEATS_PER_TICKET + ' seats.');
        }
        if (paid != null && wanted > ev.Remaining_Seats__c) {
            return soldOut();
        }
        if (seatFree && wanted > ev.Remaining_Seats__c) {
            throw fail('Only ' + Integer.valueOf(ev.Remaining_Seats__c) + ' seats are left. Please choose fewer seats.');
        }

        // 6. one booking per email per event, whoever the person is. Checked before anything is created, so a
        //    refused booking leaves no Lead or Contact behind. "Add seats" puts the extra seats on the first booking.
        RegistrationResult dup = alreadyRegistered(email, ev);
        if (dup != null && input.addSeats != true) {
            return dup;
        }
        // 6a. the guests (group bookings): checked here, before a Lead, Contact or booking exists
        List<GuestInput> guests = checkedGuests(input, email, ev.Id, wanted, dup != null);
        Integer seatsBefore = 0;
        Id contactId;
        Id accountId;
        if (dup != null) {
            if (input.addSeats != true) {
                return dup;
            }
            seatsBefore = dup.existingSeats == null ? 0 : dup.existingSeats;
            contactId = dup.contactId;
            accountId = [SELECT AccountId FROM Contact WHERE Id = :contactId].AccountId;
        } else {
            // 6b. find or create the person. A person is one Contact: the same email, first name, last name and
            //     account. If even one of those differs, a new Contact is made. An existing Contact is never
            //     changed, and no existing Lead is looked at: the Lead made here is always a new one (merging
            //     Leads is done by hand).
            Contact found = existingContact(input);
            if (found != null) {
                contactId = found.Id;
                accountId = found.AccountId;
            } else {
                Lead lead = new Lead(
                    FirstName = input.firstName.trim(),
                    LastName = input.lastName.trim(),
                    Email = email,
                    Phone = input.phone,
                    Title = input.jobTitle,
                    Company = companyFor(input),
                    Qualification__c = input.qualification,
                    Years_of_Experience__c = input.yearsOfExperience
                );
                Database.insert(lead, saveDespiteDuplicates());
                Database.LeadConvert lc = new Database.LeadConvert();
                lc.setLeadId(lead.Id);
                lc.setDoNotCreateOpportunity(true);
                // Same company typed again: reuse that Account instead of creating a duplicate.
                // An individual's personal Account ("<First> <Last> (Individual)") belongs to that one person, so it is never reused.
                String companyName = lead.Company;
                if (!isIndividual(input) && String.isNotBlank(companyName) && !companyName.endsWith('(Individual)')) {
                    List<Account> sameCompany = [
                        SELECT Id FROM Account WHERE Name = :companyName ORDER BY CreatedDate ASC LIMIT 1
                    ];
                    if (!sameCompany.isEmpty()) {
                        lc.setAccountId(sameCompany[0].Id);
                    }
                }
                lc.setConvertedStatus(
                    [SELECT MasterLabel FROM LeadStatus WHERE IsConverted = true LIMIT 1].MasterLabel
                );
                Database.LeadConvertResult lcr = Database.convertLead(lc, saveDespiteDuplicates());
                if (!lcr.isSuccess()) {
                    throw fail('Could not process your details: ' + lcr.getErrors()[0].getMessage());
                }
                contactId = lcr.getContactId();
                accountId = lcr.getAccountId();
                // 7. the details on the NEW Contact (an existing Contact is left exactly as it is)
                Contact c = new Contact(Id = contactId);
                if (!String.isBlank(input.phone)) { c.Phone = input.phone; }
                if (!String.isBlank(input.jobTitle)) { c.Title = input.jobTitle; }
                if (!String.isBlank(input.qualification)) { c.Qualification__c = input.qualification; }
                if (input.yearsOfExperience != null) { c.Years_of_Experience__c = input.yearsOfExperience; }
                Database.update(c, saveDespiteDuplicates());
            }
        }

        // 8. the booking: one Opportunity. Inserting it starts the flows (see the note at the top).
        Opportunity opp = new Opportunity(
            Name = (input.firstName.trim() + ' ' + input.lastName.trim() + ' - ' + ev.Name + (dup != null ? ' (more seats)' : '')).left(120),
            AccountId = accountId,
            CloseDate = ev.Start_Date__c == null ? Date.today() : ev.Start_Date__c.date(),
            StageName = seatFree ? 'Event Selected' : 'Pending Special Approval',
            Event__c = ev.Id,
            Attendee__c = contactId,
            Seat_Count__c = wanted,
            Registration_Status__c = seatFree ? CONFIRMED : PENDING,
            Payment_Status__c = paid != null ? 'Paid' : null
        );
        insert opp;
        saveGuests(opp.Id, guests);
        // 8b. price it: the ticket (seats x event price from the Event Tickets price book) on the booking, plus a Quote.
        //     Free events and events without a price are left as they are. Never undoes the booking.
        Boolean priced = EventPricing.priceBookings(new List<Opportunity>{ opp }) > 0;
        if (seatFree) {
            if (priced) {
                // the Quote exists and is waiting to be paid
                update new Opportunity(Id = opp.Id, StageName = 'Quote Sent');
            }
            if (paid != null) {
                // paid in full: the Quote for these seats is accepted
                List<Quote> quotes = [SELECT Id FROM Quote WHERE OpportunityId = :opp.Id];
                for (Quote q : quotes) {
                    q.Status = 'Accepted';
                }
                if (!quotes.isEmpty()) {
                    update quotes;
                }
            }
            update new Opportunity(Id = opp.Id, StageName = paid != null ? 'Closed Won - Paid' : 'Closed Won');
            // the ticket: an activated Order with the seats on it
            if (priced) {
                TicketService.issue(new Set<Id>{ opp.Id });
            }
            // the booking flow has already mailed the booker (before the guests existed): each guest gets their own
            if (!guests.isEmpty()) {
                BookingEmails.sendToGuests(new Set<Id>{ opp.Id }, 'BOOKED');
            }
        }

        RegistrationResult res = new RegistrationResult();
        res.contactId = contactId;
        res.opportunityId = opp.Id;
        res.seatCount = wanted;
        res.guestNames = new List<String>();
        for (GuestInput g : guests) {
            res.guestNames.add(g.firstName + ' ' + g.lastName);
        }
        if (dup != null) {
            res.totalSeats = seatsBefore + wanted;
        }
        Opportunity saved =[SELECT Registration_Ref__c, Amount FROM Opportunity WHERE Id = :opp.Id];
        res.registrationName = saved.Registration_Ref__c;
        res.totalPrice = saved.Amount != null && saved.Amount > 0 ? saved.Amount : null;
        if (seatFree) {
            res.outcome = 'BOOKED';
            res.message = 'You are booked! Registration ' + res.registrationName + ' | Seats: ' + wanted;
        } else {
            res.outcome = 'PENDING';
            res.message = 'We will check your special request and email you.';
            // Keep an OPEN lead while the request waits for approval.
            ensureOpenLead(input, email, ev, 'Special request pending approval', res.registrationName);
        }
        return res;
    }

    // ---------- group bookings ----------
    public static Boolean isValidEmail(String email) {
        return email != null && Pattern.matches('[a-z0-9._%+-]+@[a-z0-9-]+(\\.[a-z0-9-]+)*\\.[a-z]{2,}', email);
    }

    // "Attendee 2" ... : the booker is person 1 on a new booking. When seats are added the booker is already on the
    // booking, so the new attendees start at "Attendee 1".
    private static String guestLabel(Integer index, Boolean addingSeats) {
        return 'Attendee ' + (index + (addingSeats == true ? 1 : 2));
    }

    // The guests of a booking, cleaned up and checked; throws a message the page shows when something is wrong.
    //  - no guests sent (null): nothing to check, nothing is saved
    //  - otherwise exactly one guest per seat that is not the booker's: seats - 1, or all the new seats when seats
    //    are being added to an existing booking
    //  - each guest has a first name, last name and a valid email
    //  - no email repeats inside the booking, equals the booker's, or already holds a seat for this event (as a
    //    booker, or as a guest on another booking). One seat per person per event.
    // Called before anything is created and before a payment starts, so nobody pays for a booking that will be refused.
    public static List<GuestInput> checkedGuests(CandidateInput input, String bookerEmail, Id eventId,
                                                 Integer seats, Boolean addingSeats) {
        List<GuestInput> out = new List<GuestInput>();
        if (input == null || input.guests == null) {
            return out;
        }
        Integer needed = addingSeats == true ? seats : seats - 1;
        if (input.guests.size() != needed) {
            throw fail(needed == 0
                ? 'This booking has one seat, so there are no other attendees to add.'
                : 'Add the details of ' + needed + (needed == 1 ? ' attendee' : ' attendees') + ' for these seats.');
        }
        Set<String> seen = new Set<String>{ bookerEmail };
        for (Integer i = 0; i < input.guests.size(); i++) {
            GuestInput g = input.guests[i];
            String label = guestLabel(i, addingSeats);
            if (g == null || String.isBlank(g.firstName) || String.isBlank(g.lastName) || String.isBlank(g.email)) {
                throw fail(label + ': first name, last name and email are required.');
            }
            String e = g.email.trim().toLowerCase();
            if (!isValidEmail(e)) {
                throw fail(label + ': enter a valid email address.');
            }
            if (!seen.add(e)) {
                throw fail(label + ': this email is already used by someone else on this booking.');
            }
            GuestInput c = new GuestInput();
            c.firstName = g.firstName.trim().left(80);
            c.lastName = g.lastName.trim().left(80);
            c.email = e;
            c.phone = String.isBlank(g.phone) ? null : g.phone.trim().left(40);
            out.add(c);
        }
        if (out.isEmpty()) {
            return out;
        }
        Set<String> asked = new Set<String>(seen);
        asked.remove(bookerEmail);
        Set<String> taken = new Set<String>();
        for (Opportunity o : [
            SELECT Attendee__r.Email FROM Opportunity
            WHERE Event__c = :eventId AND Registration_Status__c IN (:CONFIRMED, :PENDING, :APPROVED)
              AND Attendee__r.Email IN :asked
        ]) {
            taken.add(o.Attendee__r.Email.toLowerCase());
        }
        for (Booking_Guest__c b : [
            SELECT Email__c FROM Booking_Guest__c
            WHERE Opportunity__r.Event__c = :eventId
              AND Opportunity__r.Registration_Status__c IN (:CONFIRMED, :PENDING, :APPROVED)
              AND Email__c IN :asked
        ]) {
            taken.add(b.Email__c.toLowerCase());
        }
        for (Integer i = 0; i < out.size(); i++) {
            if (taken.contains(out[i].email)) {
                throw fail(guestLabel(i, addingSeats) + ': ' + out[i].email + ' already has a seat for this event.');
            }
        }
        return out;
    }

    private static void saveGuests(Id bookingId, List<GuestInput> guests) {
        if (guests == null || guests.isEmpty()) {
            return;
        }
        List<Booking_Guest__c> rows = new List<Booking_Guest__c>();
        for (GuestInput g : guests) {
            rows.add(new Booking_Guest__c(
                Opportunity__c = bookingId, First_Name__c = g.firstName, Last_Name__c = g.lastName,
                Email__c = g.email, Phone__c = g.phone
            ));
        }
        insert rows;
    }

    // A paid booking whose seats are gone: nothing is booked and the payment is refunded (see PaymentService).
    private static RegistrationResult soldOut() {
        RegistrationResult r = new RegistrationResult();
        r.outcome = 'SOLD_OUT';
        r.message = 'The seats were taken before your payment arrived.';
        return r;
    }

    // Already booked (or waiting for approval) for this event with this email? Then return the "ALREADY" answer.
    // One booking per email per event: it does not matter which person or Contact the email belongs to.
    // The answer's contactId is the first booking's attendee.
    private static RegistrationResult alreadyRegistered(String email, Product2 ev) {
        List<Opportunity> existing = [
            SELECT Registration_Ref__c, Registration_Status__c, Seat_Count__c, Attendee__c FROM Opportunity
            WHERE Attendee__r.Email = :email AND Event__c = :ev.Id
              AND Registration_Status__c IN (:CONFIRMED, :PENDING, :APPROVED)
            ORDER BY CreatedDate
        ];
        if (existing.isEmpty()) {
            return null;
        }
        Integer seats = 0;
        for (Opportunity o : existing) {
            seats += o.Seat_Count__c == null ? 1 : Integer.valueOf(o.Seat_Count__c);
        }
        RegistrationResult dup = new RegistrationResult();
        dup.outcome = 'ALREADY';
        dup.contactId = existing[0].Attendee__c;
        dup.existingSeats = seats;
        dup.registrationName = existing[0].Registration_Ref__c;
        dup.message = 'You are already registered for ' + ev.Name
            + ' (' + existing[0].Registration_Ref__c + ', ' + existing[0].Registration_Status__c + ').';
        return dup;
    }

    // Full event, special requests OFF: the person cannot register, but can join the interest list.
    //  1. One entry per email per event, like a booking.
    //  2. Their Contact is used if there is an exact match (see existingContact); the interest is kept on a Closed
    //     Lost "Interest List" opportunity linked to them.
    //  3. No Contact: a new open Lead holds the details. Existing Leads are never looked at or changed.
    private static RegistrationResult recordInterest(CandidateInput input, String email, Product2 ev) {
        // Already registered for this event? Then there is nothing to be interested in.
        RegistrationResult dup = alreadyRegistered(email, ev);
        if (dup != null) {
            return dup;
        }
        Contact found = existingContact(input);
        Id contactId = found == null ? null : found.Id;
        Id accountId = found == null ? null : found.AccountId;

        String oppName = (input.firstName.trim() + ' ' + input.lastName.trim() + ' - ' + ev.Name).left(120);
        String interestLine = 'Interested in: ' + ev.Name;
        Boolean alreadyListed = [
            SELECT COUNT() FROM Opportunity
            WHERE Attendee__r.Email = :email AND Event__c = :ev.Id AND Registration_Status__c = :INTEREST
        ] > 0;
        if (!alreadyListed && contactId == null) {
            // Someone with no Contact is on the list through their Lead. Read only: a repeat press must not make a
            // second entry, but that Lead is never changed or merged.
            for (Lead l : [SELECT Description FROM Lead WHERE Email = :email AND IsConverted = false]) {
                if (l.Description != null && l.Description.contains(interestLine)) {
                    alreadyListed = true;
                }
            }
        }

        if (contactId == null && !alreadyListed) {
            Lead lead = newLead(input, email, interestLine);
            Database.insert(lead, saveDespiteDuplicates());
        }

        RegistrationResult res = new RegistrationResult();
        res.outcome = 'FULL';
        res.interestRecorded = true;
        res.contactId = contactId;
        if (alreadyListed) {
            res.message = 'This event is full. You are already on the interest list for ' + ev.Name + '.';
            return res;
        }

        Opportunity opp = new Opportunity(
            Name = oppName,
            AccountId = accountId,
            CloseDate = ev.Start_Date__c == null ? Date.today() : ev.Start_Date__c.date(),
            StageName = 'Closed Lost',
            Event__c = ev.Id,
            Attendee__c = contactId,
            Registration_Status__c = INTEREST,
            Loss_Reason__c = 'Event Full',
            Description = interestLine + ' (event full, special requests off)'
        );
        insert opp;
        res.opportunityId = opp.Id;
        res.message = 'This event is full. You are on the interest list, and we will tell you if a seat opens up.';
        return res;
    }

    // The Contact this form belongs to, or null when there is none. A Contact is reused only when the email, first
    // name, last name AND account all match (SOQL text comparison ignores upper/lower case). The account is the
    // person's own "<First> <Last> (Individual)" account, or the company named in the form. If even one of them
    // differs, there is no match and the caller makes a new Contact.
    public static Contact existingContact(CandidateInput input) {
        if (input == null || String.isBlank(input.email) || String.isBlank(input.firstName) || String.isBlank(input.lastName)) {
            return null;
        }
        String email = input.email.trim().toLowerCase();
        String first = input.firstName.trim();
        String last = input.lastName.trim();
        String accountName = companyFor(input);
        List<Contact> found = [
            SELECT Id, AccountId FROM Contact
            WHERE Email = :email AND FirstName = :first AND LastName = :last AND Account.Name = :accountName
            ORDER BY CreatedDate LIMIT 1
        ];
        return found.isEmpty() ? null : found[0];
    }

    // Individual, unless they said Company (or an older caller sent a company without saying which).
    private static Boolean isIndividual(CandidateInput input) {
        if (input.accountType == 'Individual') {
            return true;
        }
        if (input.accountType == 'Company') {
            return false;
        }
        return String.isBlank(input.company);
    }

    // The Lead's Company, which becomes the Account's name when the Lead is converted.
    // Individual: "<First> <Last> (Individual)", a personal Account for that one person.
    private static String companyFor(CandidateInput input) {
        if (isIndividual(input) || String.isBlank(input.company)) {
            return (input.firstName.trim() + ' ' + input.lastName.trim() + ' (Individual)').left(255);
        }
        return input.company.trim();
    }

    // A Lead with every detail the person gave us filled in. Company: see companyFor.
    private static Lead newLead(CandidateInput input, String email, String note) {
        return new Lead(
            FirstName = input.firstName.trim(),
            LastName = input.lastName.trim(),
            Email = email,
            Phone = input.phone,
            Title = input.jobTitle,
            Company = companyFor(input),
            Qualification__c = input.qualification,
            Years_of_Experience__c = input.yearsOfExperience,
            Status = 'Open - Not Contacted',
            LeadSource = 'Web',
            Description = note
        );
    }

    // Pending requests only: the person is turned into a Contact above (the booking needs one),
    // and we ALSO make an OPEN Lead for follow-up. It is always a new Lead; existing Leads are left alone.
    private static void ensureOpenLead(CandidateInput input, String email, Product2 ev,
                                       String reason, String registrationName) {
        Lead lead = newLead(input, email,
            reason + ': ' + ev.Name + (registrationName == null ? '' : ' (' + registrationName + ')'));
        Database.insert(lead, saveDespiteDuplicates());
    }

    // The org's duplicate rules (e.g. the standard Lead/Contact rules, which match
    // on similar names) are "Allow + Alert". From Apex an alert is treated as an
    // error unless we say "save anyway". A Contact is reused only on an exact match, so a near-match
    // (a different name or account) is meant to be a new person.
    private static Database.DMLOptions saveDespiteDuplicates() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        dml.DuplicateRuleHeader.runAsCurrentUser = true;
        dml.OptAllOrNone = true;
        return dml;
    }

    private static AuraHandledException fail(String msg) {
        AuraHandledException e = new AuraHandledException(msg);
        e.setMessage(msg);
        return e;
    }
}
