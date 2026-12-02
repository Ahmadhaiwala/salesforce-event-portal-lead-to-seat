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
//
// EVERY EVENT HAS ITS OWN PEOPLE. Nothing is matched across events: booking a second event makes a new
// Lead, Contact and Account, even with the same email or company. The only matching is inside one event:
//   - the same email cannot hold two live bookings on the same event (found through the booking's Contact)
//   - an open Lead is reused only when it is about this same event (its Description names the event)
//   - an Account is reused only when the same company name already has a booking on this same event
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
        @AuraEnabled public String company { get; set; }
        @AuraEnabled public Integer yearsOfExperience { get; set; }
        // The event's Product2 Id.
        @AuraEnabled public Id eventId { get; set; }
        // How many seats the visitor wants (1 to 5). Blank means 1.
        @AuraEnabled public Integer seatCount { get; set; }
    }

    public class RegistrationResult {
        @AuraEnabled public String outcome;
        @AuraEnabled public String registrationName;
        @AuraEnabled public String message;
        @AuraEnabled public Id contactId;
        @AuraEnabled public Id opportunityId;
        @AuraEnabled public Boolean interestRecorded;
        @AuraEnabled public Integer seatCount;
    }

    public static final Integer MAX_SEATS_PER_TICKET = 5;

    // Registration Status values on the Opportunity.
    private static final String CONFIRMED = 'Confirmed';
    private static final String PENDING = 'Pending Approval';
    private static final String APPROVED = 'Approved';
    private static final String INTEREST = 'Interest List';

    @AuraEnabled
    public static RegistrationResult registerCandidate(CandidateInput input) {
        try {
            return process(input);
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw fail(e.getMessage());
        }
    }

    private static RegistrationResult process(CandidateInput input) {
        // 1. validate
        if (input == null || String.isBlank(input.firstName) || String.isBlank(input.lastName)
            || String.isBlank(input.email) || input.eventId == null) {
            throw fail('First name, last name, email and event are required.');
        }
        // 2. normalise
        String email = input.email.trim().toLowerCase();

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

        // 5b. Full and special requests are OFF: nothing to register. The person joins the interest
        //     list instead, as a Lead of their own for this event.
        if (!seatFree && !special) {
            return recordInterest(input, email, ev);
        }

        // 5c. How many seats: 1 to 5 (blank means 1). There is no seat to pick, only a number.
        //     Seats free: the number must fit in what is left (the event row is locked, so the count is current).
        //     Full event that takes special requests: the number is what the approver is asked for.
        Integer wanted = input.seatCount == null ? 1 : input.seatCount;
        if (wanted < 1 || wanted > MAX_SEATS_PER_TICKET) {
            throw fail('Choose between 1 and ' + MAX_SEATS_PER_TICKET + ' seats.');
        }
        if (seatFree && wanted > ev.Remaining_Seats__c) {
            throw fail('Only ' + Integer.valueOf(ev.Remaining_Seats__c) + ' seats are left. Please choose fewer seats.');
        }

        // 6. already booked (or waiting for approval) on THIS event under this email? Don't book twice.
        RegistrationResult dup = alreadyRegistered(email, ev);
        if (dup != null) {
            return dup;
        }

        // 6b. a new Contact for this event. The Lead is this event's open Lead if there is one (for example
        //     an earlier interest-list entry), otherwise a new one. Converting it always creates a NEW Contact.
        Lead lead = findOpenLeadFor(email, ev);
        if (lead == null) {
            lead = new Lead(
                FirstName = input.firstName.trim(),
                LastName = input.lastName.trim(),
                Email = email,
                Phone = input.phone,
                Title = input.jobTitle,
                Company = String.isBlank(input.company)
                    ? input.lastName.trim() + ' (Individual)'
                    : input.company.trim(),
                Qualification__c = input.qualification,
                Years_of_Experience__c = input.yearsOfExperience
            );
            Database.insert(lead, saveDespiteDuplicates());
        }
        Database.LeadConvert lc = new Database.LeadConvert();
        lc.setLeadId(lead.Id);
        lc.setDoNotCreateOpportunity(true);
        // Same company typed again FOR THIS EVENT: reuse that Account. Another event always gets its own Account.
        // "<Last name> (Individual)" is a placeholder for people with no company, so it is never reused.
        String companyName = lead.Company;
        if (String.isNotBlank(companyName) && !companyName.endsWith('(Individual)')) {
            List<Account> sameCompany = [
                SELECT Id FROM Account
                WHERE Name = :companyName AND Id IN (SELECT AccountId FROM Opportunity WHERE Event__c = :ev.Id)
                ORDER BY CreatedDate ASC LIMIT 1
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
        Id contactId = lcr.getContactId();
        Id accountId = lcr.getAccountId();

        // 7. update contact with latest details
        Contact c = new Contact(Id = contactId);
        if (!String.isBlank(input.phone)) { c.Phone = input.phone; }
        if (!String.isBlank(input.jobTitle)) { c.Title = input.jobTitle; }
        if (!String.isBlank(input.qualification)) { c.Qualification__c = input.qualification; }
        if (input.yearsOfExperience != null) { c.Years_of_Experience__c = input.yearsOfExperience; }
        Database.update(c, saveDespiteDuplicates());

        // 8. the booking: one Opportunity. Inserting it starts the flows (see the note at the top).
        Opportunity opp = new Opportunity(
            Name = (input.firstName.trim() + ' ' + input.lastName.trim() + ' - ' + ev.Name).left(120),
            AccountId = accountId,
            CloseDate = ev.Start_Date__c == null ? Date.today() : ev.Start_Date__c.date(),
            StageName = seatFree ? 'Closed Won' : 'Prospecting',
            Event__c = ev.Id,
            Attendee__c = contactId,
            Seat_Count__c = wanted,
            Registration_Status__c = seatFree ? CONFIRMED : PENDING
        );
        insert opp;

        RegistrationResult res = new RegistrationResult();
        res.contactId = contactId;
        res.opportunityId = opp.Id;
        res.seatCount = wanted;
        res.registrationName = [SELECT Registration_Ref__c FROM Opportunity WHERE Id = :opp.Id].Registration_Ref__c;
        if (seatFree) {
            res.outcome = 'BOOKED';
            res.message = 'You are booked! Registration ' + res.registrationName + ' | Seats: ' + wanted;
            closeOpenLeads(email, ev);   // they got a seat for this event: no longer a lead to chase for it
        } else {
            res.outcome = 'PENDING';
            res.message = 'We will check your special request and email you.';
            // Keep an OPEN lead for this event while the request waits for approval.
            ensureOpenLead(input, email, ev, res.registrationName);
        }
        return res;
    }

    // Already booked (or waiting for approval) on this event under this email? Then return the "ALREADY" answer.
    // Looked up through the booking's Contact, because every event has its own Contact for the same person.
    private static RegistrationResult alreadyRegistered(String email, Product2 ev) {
        List<Opportunity> existing = [
            SELECT Registration_Ref__c, Registration_Status__c, Attendee__c FROM Opportunity
            WHERE Attendee__r.Email = :email AND Event__c = :ev.Id
              AND Registration_Status__c IN (:CONFIRMED, :PENDING, :APPROVED)
            LIMIT 1
        ];
        if (existing.isEmpty()) {
            return null;
        }
        RegistrationResult dup = new RegistrationResult();
        dup.outcome = 'ALREADY';
        dup.contactId = existing[0].Attendee__c;
        dup.registrationName = existing[0].Registration_Ref__c;
        dup.message = 'You are already registered for ' + ev.Name
            + ' (' + existing[0].Registration_Ref__c + ', ' + existing[0].Registration_Status__c + ').';
        return dup;
    }

    // The two lines a Lead's Description can carry about an event. They are how a Lead is tied to one event.
    private static String interestLine(Product2 ev) {
        return 'Interested in: ' + ev.Name;
    }
    private static String pendingLinePrefix(Product2 ev) {
        return 'Special request pending approval: ' + ev.Name;
    }

    // This person's open Lead FOR THIS EVENT, or null. Open = not converted and not closed. A Lead about
    // another event is not a match, so each event keeps its own Lead.
    private static Lead findOpenLeadFor(String email, Product2 ev) {
        List<Lead> leads = [
            SELECT Id, Company, Description FROM Lead
            WHERE Email = :email AND IsConverted = false AND Status != 'Closed - Not Converted'
        ];
        for (Lead l : leads) {
            if (mentionsEvent(l.Description, ev)) {
                return l;
            }
        }
        return null;
    }

    private static Boolean mentionsEvent(String description, Product2 ev) {
        if (String.isBlank(description)) {
            return false;
        }
        String interest = interestLine(ev);
        String pending = pendingLinePrefix(ev);
        for (String line : description.split('\n')) {
            String t = line.trim();
            if (t == interest || t == pending || t.startsWith(pending + ' (')) {
                return true;
            }
        }
        return false;
    }

    // Full event, special requests OFF: the person cannot register, but can join the interest list.
    //  1. Already booked on this event under this email? Then there is nothing to be interested in.
    //  2. Nothing is matched across events. The person gets a Lead of their own for THIS event (never a
    //     Contact), with every detail filled in. It is NOT converted, so it stays a Lead until someone follows up.
    //  3. Joining the same event again finds that Lead (its Description names the event) and adds nothing.
    //  4. A Closed Lost "Interest List" opportunity also keeps the lost demand in the numbers.
    private static RegistrationResult recordInterest(CandidateInput input, String email, Product2 ev) {
        RegistrationResult dup = alreadyRegistered(email, ev);
        if (dup != null) {
            return dup;
        }

        RegistrationResult res = new RegistrationResult();
        res.outcome = 'FULL';
        res.interestRecorded = true;
        if (findOpenLeadFor(email, ev) != null) {
            res.message = 'This event is full. You are already on the interest list for ' + ev.Name + '.';
            return res;
        }

        Database.insert(newLead(input, email, interestLine(ev)), saveDespiteDuplicates());

        Opportunity opp = new Opportunity(
            Name = (input.firstName.trim() + ' ' + input.lastName.trim() + ' - ' + ev.Name).left(120),
            CloseDate = ev.Start_Date__c == null ? Date.today() : ev.Start_Date__c.date(),
            StageName = 'Closed Lost',
            Event__c = ev.Id,
            Registration_Status__c = INTEREST,
            Description = interestLine(ev) + ' (event full, special requests off) - ' + email
        );
        insert opp;
        res.opportunityId = opp.Id;
        res.message = 'This event is full. You are on the interest list, and we will tell you if a seat opens up.';
        return res;
    }

    // A Lead with every detail the person gave us filled in. Company falls back to "<Last name> (Individual)".
    private static Lead newLead(CandidateInput input, String email, String note) {
        return new Lead(
            FirstName = input.firstName.trim(),
            LastName = input.lastName.trim(),
            Email = email,
            Phone = input.phone,
            Title = input.jobTitle,
            Company = String.isBlank(input.company) ? input.lastName.trim() + ' (Individual)' : input.company.trim(),
            Qualification__c = input.qualification,
            Years_of_Experience__c = input.yearsOfExperience,
            Status = 'Open - Not Contacted',
            LeadSource = 'Web',
            Description = note
        );
    }

    // Pending requests only: the person is turned into a Contact above (the booking needs one),
    // and we ALSO keep one OPEN Lead for follow-up, for this event only.
    // Never creates a second open lead for the same email and event.
    private static void ensureOpenLead(CandidateInput input, String email, Product2 ev, String registrationName) {
        if (findOpenLeadFor(email, ev) != null) {
            return;
        }
        Database.insert(
            newLead(input, email, pendingLinePrefix(ev) + (registrationName == null ? '' : ' (' + registrationName + ')')),
            saveDespiteDuplicates()
        );
    }

    // A person who now has a seat on this event is no longer a lead to chase for it.
    // Leads about other events stay open.
    private static void closeOpenLeads(String email, Product2 ev) {
        List<Lead> toClose = new List<Lead>();
        for (Lead l : [
            SELECT Id, Description FROM Lead
            WHERE Email = :email AND IsConverted = false AND Status != 'Closed - Not Converted'
        ]) {
            if (mentionsEvent(l.Description, ev)) {
                l.Status = 'Closed - Not Converted';
                toClose.add(l);
            }
        }
        if (!toClose.isEmpty()) {
            Database.update(toClose, saveDespiteDuplicates());
        }
    }

    // The org's duplicate rules (e.g. the standard Lead rule, which matches on similar names) are
    // "Allow + Alert". From Apex an alert is treated as an error unless we say "save anyway".
    // The Contact and Account duplicate rules are switched off, and this class no longer de-duplicates
    // across events on purpose: a same-name or same-email person on another event is a new person here.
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
