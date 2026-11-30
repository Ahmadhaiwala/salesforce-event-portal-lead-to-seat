// "without sharing" so the public Experience site (guest user) can find existing
// Contacts/Leads by email and create records. Safe because this class only accepts
// the wizard's fields, validates them itself, and returns only the outcome.
// API version is pinned to 62.0 for the same guest-user reason as EventController.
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
        @AuraEnabled public Id eventId { get; set; }
        // Events with a venue: the exact seats the visitor picked (1 to 5).
        @AuraEnabled public List<Id> seatIds { get; set; }
        // Full event that takes special requests: how many seats are being asked for (1 to 5).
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
        @AuraEnabled public String seatLabels;
    }

    public static final Integer MAX_SEATS_PER_TICKET = 5;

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

        // 3. lock + read event
        List<Event__c> events = [
            SELECT Id, Name, Start_Date__c, Status__c, Remaining_Seats__c, Allow_Special_Requests__c, Venue__c
            FROM Event__c WHERE Id = :input.eventId FOR UPDATE
        ];
        if (events.isEmpty()) {
            throw fail('Event not found.');
        }
        Event__c ev = events[0];
        // 4. event open?
        if (ev.Status__c != 'Open') {
            throw fail('This event is no longer open.');
        }
        // 5. decide
        Boolean seatFree = ev.Remaining_Seats__c != null && ev.Remaining_Seats__c > 0;
        Boolean special = ev.Allow_Special_Requests__c == true;

        // 5b. Full and special requests are OFF: nothing to register. The person joins the interest
        //     list instead (Contact checked first; a Lead only if they are not already a Contact).
        if (!seatFree && !special) {
            return recordInterest(input, email, ev);
        }

        // 5c. How many seats, and which ones.
        //     Event with a venue and seats free: the visitor must pick 1 to 5 exact seats, all free for this event.
        //     Full event that takes special requests: no seats yet, only a count (1 to 5) for the approver.
        //     Event without a venue (older events): one seat, nothing to pick.
        Boolean seated = ev.Venue__c != null;
        Integer wanted = 1;
        List<Seat__c> chosenSeats = new List<Seat__c>();
        if (seatFree && seated) {
            chosenSeats = validateSeats(input, ev);
            wanted = chosenSeats.size();
        } else if (!seatFree) {
            wanted = input.seatCount == null ? 1 : input.seatCount;
            if (wanted < 1 || wanted > MAX_SEATS_PER_TICKET) {
                throw fail('You can ask for 1 to ' + MAX_SEATS_PER_TICKET + ' seats.');
            }
        }
        if (seatFree && wanted > ev.Remaining_Seats__c) {
            throw fail('Only ' + Integer.valueOf(ev.Remaining_Seats__c) + ' seats are left. Please choose fewer seats.');
        }

        // 6. find or create the person
        Id accountId;
        Id contactId;
        List<Contact> contacts = [SELECT Id, AccountId FROM Contact WHERE Email = :email LIMIT 1];
        if (!contacts.isEmpty()) {
            contactId = contacts[0].Id;
            accountId = contacts[0].AccountId;
        } else {
            List<Lead> leads = [
                SELECT Id, Company FROM Lead WHERE Email = :email AND IsConverted = false LIMIT 1
            ];
            Lead lead;
            if (!leads.isEmpty()) {
                lead = leads[0];
            } else {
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
            // Same company typed again: reuse that Account instead of creating a duplicate.
            // "<Last name> (Individual)" is a placeholder for people with no company, so it is never reused.
            String companyName = lead.Company;
            if (String.isNotBlank(companyName) && !companyName.endsWith('(Individual)')) {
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
        }

        // 6b. already registered for this event? Don't book twice.
        List<Registration__c> existing = [
            SELECT Name, Status__c FROM Registration__c
            WHERE Contact__c = :contactId AND Event__c = :ev.Id
              AND Status__c IN ('Confirmed', 'Pending Approval', 'Approved')
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            RegistrationResult dup = new RegistrationResult();
            dup.outcome = 'ALREADY';
            dup.contactId = contactId;
            dup.registrationName = existing[0].Name;
            dup.message = 'You are already registered for ' + ev.Name
                + ' (' + existing[0].Name + ', ' + existing[0].Status__c + ').';
            return dup;
        }

        // 7. update contact with latest details
        Contact c = new Contact(Id = contactId);
        if (!String.isBlank(input.phone)) { c.Phone = input.phone; }
        if (!String.isBlank(input.jobTitle)) { c.Title = input.jobTitle; }
        if (!String.isBlank(input.qualification)) { c.Qualification__c = input.qualification; }
        if (input.yearsOfExperience != null) { c.Years_of_Experience__c = input.yearsOfExperience; }
        Database.update(c, saveDespiteDuplicates());

        // 8. opportunity (always)
        Opportunity opp = new Opportunity(
            Name = (input.firstName.trim() + ' ' + input.lastName.trim() + ' - ' + ev.Name).left(120),
            AccountId = accountId,
            CloseDate = ev.Start_Date__c == null ? Date.today() : ev.Start_Date__c.date(),
            StageName = 'Prospecting'
        );
        insert opp;

        // 9. contact role
        insert new OpportunityContactRole(
            OpportunityId = opp.Id, ContactId = contactId, Role = 'Attendee', IsPrimary = true
        );

        RegistrationResult res = new RegistrationResult();
        res.contactId = contactId;
        res.opportunityId = opp.Id;

        // 10. registration
        Registration__c reg = new Registration__c(
            Event__c = ev.Id,
            Contact__c = contactId,
            Opportunity__c = opp.Id,
            Status__c = seatFree ? 'Confirmed' : 'Pending Approval',
            Seat_Count__c = wanted
        );
        List<String> labels = new List<String>();
        for (Seat__c st : chosenSeats) {
            labels.add(st.Name);
        }
        if (!labels.isEmpty()) {
            reg.Seat_Labels__c = String.join(labels, ', ').left(255);
        }
        insert reg;   // Confirmed: the sit_engine flow takes Seat_Count__c seats off the event
        res.registrationName = [SELECT Name FROM Registration__c WHERE Id = :reg.Id].Name;
        res.seatCount = wanted;
        res.seatLabels = labels.isEmpty() ? null : String.join(labels, ', ');
        if (!chosenSeats.isEmpty()) {
            saveSeats(reg.Id, ev.Id, chosenSeats);
        }
        if (seatFree) {
            res.outcome = 'BOOKED';
            res.message = 'You are booked! Registration ' + res.registrationName
                + (labels.isEmpty() ? '' : ' | Seats: ' + String.join(labels, ', '));
            closeOpenLeads(email);   // they got a seat: no longer a lead to chase
        } else {
            res.outcome = 'PENDING';
            res.message = 'We will check your special request and email you.';
            // Keep an OPEN lead while the request waits for approval.
            ensureOpenLead(input, email, ev, 'Special request pending approval', res.registrationName);
        }
        return res;
    }

    // The seats the visitor picked: 1 to 5, no repeats, all in this event's venue, none already booked for it.
    private static List<Seat__c> validateSeats(CandidateInput input, Event__c ev) {
        Set<Id> ids = new Set<Id>();
        if (input.seatIds != null) {
            for (Id sid : input.seatIds) {
                if (sid != null) {
                    ids.add(sid);
                }
            }
        }
        if (ids.isEmpty() || ids.size() > MAX_SEATS_PER_TICKET) {
            throw fail('Choose between 1 and ' + MAX_SEATS_PER_TICKET + ' seats.');
        }
        List<Seat__c> seats = [
            SELECT Id, Name FROM Seat__c WHERE Id IN :ids AND Venue__c = :ev.Venue__c ORDER BY Name
        ];
        if (seats.size() != ids.size()) {
            throw fail('One of those seats does not belong to this event. Please choose again.');
        }
        List<Registration_Seat__c> taken = [
            SELECT Seat__r.Name FROM Registration_Seat__c WHERE Event__c = :ev.Id AND Seat__c IN :ids LIMIT 1
        ];
        if (!taken.isEmpty()) {
            throw fail('Seat ' + taken[0].Seat__r.Name + ' was just taken. Please choose your seats again.');
        }
        return seats;
    }

    // One Registration Seat per seat. The unique key (event + seat) makes a double booking impossible
    // even if two bookings ever got past the checks above.
    private static void saveSeats(Id registrationId, Id eventId, List<Seat__c> seats) {
        List<Registration_Seat__c> rows = new List<Registration_Seat__c>();
        for (Seat__c st : seats) {
            rows.add(new Registration_Seat__c(
                Registration__c = registrationId,
                Event__c = eventId,
                Seat__c = st.Id,
                Seat_Key__c = String.valueOf(eventId) + '-' + String.valueOf(st.Id)
            ));
        }
        try {
            insert rows;
        } catch (DmlException e) {
            throw fail('One of those seats was just taken. Please choose your seats again.');
        }
    }

    // Full event, special requests OFF: the person cannot register, but can join the interest list.
    //  1. Look in Contacts FIRST. A person who is already a Contact must not also become a Lead.
    //  2. Not a Contact: reuse their open Lead, or create one with every detail filled in. It is NOT
    //     converted, so they stay a Lead until someone follows up.
    //  3. The interest list is kept on the Lead: one "Interested in: <event>" line per event.
    //     (For a Contact, the interest is kept on a Closed Lost opportunity linked to them.)
    //  4. The Closed Lost opportunity also keeps the lost demand in the numbers.
    private static RegistrationHandler.RegistrationResult recordInterest(CandidateInput input, String email, Event__c ev) {
        List<Contact> contacts = [SELECT Id, AccountId FROM Contact WHERE Email = :email LIMIT 1];
        Id contactId = contacts.isEmpty() ? null : contacts[0].Id;
        Id accountId = contacts.isEmpty() ? null : contacts[0].AccountId;

        // Already registered for this event? Then there is nothing to be interested in.
        if (contactId != null) {
            List<Registration__c> existing = [
                SELECT Name, Status__c FROM Registration__c
                WHERE Contact__c = :contactId AND Event__c = :ev.Id
                  AND Status__c IN ('Confirmed', 'Pending Approval', 'Approved')
                LIMIT 1
            ];
            if (!existing.isEmpty()) {
                RegistrationResult dup = new RegistrationResult();
                dup.outcome = 'ALREADY';
                dup.contactId = contactId;
                dup.registrationName = existing[0].Name;
                dup.message = 'You are already registered for ' + ev.Name
                    + ' (' + existing[0].Name + ', ' + existing[0].Status__c + ').';
                return dup;
            }
        }

        String oppName = (input.firstName.trim() + ' ' + input.lastName.trim() + ' - ' + ev.Name).left(120);
        String interestLine = 'Interested in: ' + ev.Name;
        Boolean alreadyListed;

        if (contactId == null) {
            List<Lead> openLeads = [
                SELECT Id, Description FROM Lead
                WHERE Email = :email AND IsConverted = false AND Status != 'Closed - Not Converted'
                LIMIT 1
            ];
            if (openLeads.isEmpty()) {
                Lead lead = newLead(input, email, interestLine);
                Database.insert(lead, saveDespiteDuplicates());
                alreadyListed = false;
            } else {
                Lead lead = openLeads[0];
                alreadyListed = lead.Description != null && lead.Description.contains(interestLine);
                if (!alreadyListed) {
                    lead.Description = String.isBlank(lead.Description) ? interestLine : lead.Description + '\n' + interestLine;
                    Database.update(lead, saveDespiteDuplicates());
                }
            }
        } else {
            alreadyListed = [
                SELECT COUNT() FROM OpportunityContactRole
                WHERE ContactId = :contactId AND Opportunity.Name = :oppName AND Opportunity.StageName = 'Closed Lost'
            ] > 0;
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
            Description = interestLine + ' (event full, special requests off)'
        );
        insert opp;
        if (contactId != null) {
            insert new OpportunityContactRole(OpportunityId = opp.Id, ContactId = contactId, Role = 'Attendee', IsPrimary = true);
        }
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
    // Pending requests only: the person is turned into a Contact above (the registration and Emails C/D need one),
    // and we ALSO keep one OPEN Lead for follow-up.
    // Never creates a second open lead for the same email.
    private static void ensureOpenLead(CandidateInput input, String email, Event__c ev,
                                       String reason, String registrationName) {
        List<Lead> openLeads = [
            SELECT Id FROM Lead
            WHERE Email = :email AND IsConverted = false AND Status != 'Closed - Not Converted'
            LIMIT 1
        ];
        if (!openLeads.isEmpty()) {
            return;
        }
        Lead lead = new Lead(
            FirstName = input.firstName.trim(),
            LastName = input.lastName.trim(),
            Email = email,
            Phone = input.phone,
            Title = input.jobTitle,
            Company = String.isBlank(input.company)
                ? input.lastName.trim() + ' (Individual)'
                : input.company.trim(),
            Qualification__c = input.qualification,
            Years_of_Experience__c = input.yearsOfExperience,
            Status = 'Open - Not Contacted',
            LeadSource = 'Web',
            Description = reason + ': ' + ev.Name + (registrationName == null ? '' : ' (' + registrationName + ')')
        );
        Database.insert(lead, saveDespiteDuplicates());
    }

    // A person who now has a seat is no longer a lead to chase.
    private static void closeOpenLeads(String email) {
        List<Lead> leads = [
            SELECT Id FROM Lead
            WHERE Email = :email AND IsConverted = false AND Status != 'Closed - Not Converted'
        ];
        if (leads.isEmpty()) {
            return;
        }
        for (Lead l : leads) {
            l.Status = 'Closed - Not Converted';
        }
        Database.update(leads, saveDespiteDuplicates());
    }
    // The org's duplicate rules (e.g. the standard Lead/Contact rules, which match
    // on similar names) are "Allow + Alert". From Apex an alert is treated as an
    // error unless we say "save anyway". This class already de-duplicates by email,
    // so a same-name person with a different email is meant to be a new person.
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