/**
 * EventController - Apex backend for the registrationWizard LWC.
 *
 *  getOpenEvents()      -> feeds screen 3 (pick an event) with live seat counts
 *  registerCandidate()  -> runs when the user presses Submit
 *
 * Business rules (same as the Day 1 design):
 *   - Always capture the person: reuse a Contact with the same email, otherwise
 *     create a Lead and convert it to Account + Contact. (De-duplication)
 *   - ALWAYS create an Opportunity, even if the event is full: the interest is valuable.
 *   - Seat free                -> Registration = Confirmed,        Opportunity = Closed Won
 *   - Full + special requests  -> Registration = Pending Approval, Opportunity = Prospecting (open)
 *   - Full, no special request -> NO Registration (the Block_When_Full rule would reject it),
 *                                 Opportunity = Closed Lost, user is told to pick another event
 *
 * The seat count itself is NOT decremented here. For a Confirmed registration the
 * Seat_Engine flow does it; for an approved VIP request RegistrationHandler does it.
 */
public with sharing class EventController {

    public static final String OUTCOME_BOOKED  = 'BOOKED';
    public static final String OUTCOME_PENDING = 'PENDING';
    public static final String OUTCOME_FULL    = 'FULL';

    /** What the LWC receives back after Submit. */
    public class RegistrationResult {
        @AuraEnabled public String outcome;
        @AuraEnabled public String message;
        @AuraEnabled public Id registrationId;
    }

    // ------------------------------------------------------------------
    // Screen 3: list of open events for the next 4 months
    // ------------------------------------------------------------------
    @AuraEnabled(cacheable=true)
    public static List<Event__c> getOpenEvents() {
        Datetime nowTime  = System.now();
        Datetime horizon  = nowTime.addMonths(4);
        return [
            SELECT Id, Name, Start_DateTime__c, Max_Seats__c, Remaining_Seats__c, Allow_Special_Requests__c
            FROM Event__c
            WHERE Status__c = 'Open'
              AND Start_DateTime__c >= :nowTime
              AND Start_DateTime__c <= :horizon
            WITH USER_MODE
            ORDER BY Start_DateTime__c ASC
        ];
    }

    // ------------------------------------------------------------------
    // Submit button
    // ------------------------------------------------------------------
    @AuraEnabled
    public static RegistrationResult registerCandidate(Map<String, Object> data) {
        String firstName = asText(data, 'firstName');
        String lastName  = asText(data, 'lastName');
        String email     = asText(data, 'email');
        String eventId   = asText(data, 'eventId');

        if (String.isBlank(firstName) || String.isBlank(lastName)
                || String.isBlank(email) || String.isBlank(eventId)) {
            throw fail('First name, last name, email and an event are required.');
        }

        // Lock the event row until this transaction ends, so two people cannot
        // both grab the last seat at the same moment (race condition).
        List<Event__c> events = [
            SELECT Id, Name, Start_DateTime__c, Remaining_Seats__c, Allow_Special_Requests__c
            FROM Event__c
            WHERE Id = :eventId
            FOR UPDATE
        ];
        if (events.isEmpty()) {
            throw fail('That event could not be found.');
        }
        Event__c ev = events[0];

        Boolean seatFree = ev.Remaining_Seats__c != null && ev.Remaining_Seats__c > 0;
        Boolean special  = ev.Allow_Special_Requests__c == true;

        // 1. Find or create the Contact (de-duplicate by email)
        Contact person = findOrCreateContact(data, firstName, lastName, email);

        // 2. Always log the Opportunity
        String stage = seatFree ? 'Closed Won' : (special ? 'Prospecting' : 'Closed Lost');
        Opportunity opp = new Opportunity(
            Name      = ev.Name + ' - ' + firstName + ' ' + lastName,
            StageName = stage,
            CloseDate = ev.Start_DateTime__c != null ? ev.Start_DateTime__c.date() : Date.today().addDays(30),
            AccountId = person.AccountId
        );
        insert opp;
        insert new OpportunityContactRole(OpportunityId = opp.Id, ContactId = person.Id, IsPrimary = true);

        RegistrationResult result = new RegistrationResult();

        // 3. Decide the outcome
        if (!seatFree && !special) {
            result.outcome = OUTCOME_FULL;
            result.message = 'Sorry, this event is full. Please choose another upcoming event.';
            return result;
        }

        Registration__c reg = new Registration__c(
            Event__c       = ev.Id,
            Contact__c     = person.Id,
            Opportunity__c = opp.Id,
            Email__c       = email,
            First_Name__c  = firstName,
            Status__c      = seatFree ? 'Confirmed' : 'Pending Approval'
        );
        insert reg;   // Confirmed -> Seat_Engine flow takes the seat and sends Email A

        result.registrationId = reg.Id;
        if (seatFree) {
            result.outcome = OUTCOME_BOOKED;
            result.message = 'You are booked! A confirmation email is on its way.';
        } else {
            result.outcome = OUTCOME_PENDING;
            result.message = 'The event is full, but we will check your special request and get back to you.';
        }
        return result;
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    /** Reuse a Contact with this email; else reuse/create a Lead and convert it. */
    private static Contact findOrCreateContact(Map<String, Object> data, String firstName,
                                               String lastName, String email) {
        List<Contact> existing = [SELECT Id, AccountId FROM Contact WHERE Email = :email LIMIT 1];
        if (!existing.isEmpty()) {
            return existing[0];
        }

        Lead lead;
        List<Lead> openLeads = [SELECT Id FROM Lead WHERE Email = :email AND IsConverted = false LIMIT 1];
        if (!openLeads.isEmpty()) {
            lead = openLeads[0];
        } else {
            String company = asText(data, 'company');
            lead = new Lead(
                FirstName   = firstName,
                LastName    = lastName,
                Email       = email,
                Phone       = asText(data, 'phone'),
                Title       = asText(data, 'jobTitle'),
                Company     = String.isBlank(company) ? 'Individual' : company,
                LeadSource  = 'Web',
                Description = 'Qualification: ' + asText(data, 'qualification')
                            + ' | Years of experience: ' + asText(data, 'yearsExperience')
            );
            insert lead;
        }

        Database.LeadConvert conversion = new Database.LeadConvert();
        conversion.setLeadId(lead.Id);
        conversion.setConvertedStatus(convertedStatus());
        conversion.setDoNotCreateOpportunity(true);   // we create our own Opportunity
        Database.LeadConvertResult converted = Database.convertLead(conversion);
        if (!converted.isSuccess()) {
            throw fail('Could not create your contact record.');
        }
        return new Contact(Id = converted.getContactId(), AccountId = converted.getAccountId());
    }

    private static String convertedStatus() {
        return [SELECT MasterLabel FROM LeadStatus WHERE IsConverted = true LIMIT 1].MasterLabel;
    }

    private static String asText(Map<String, Object> data, String key) {
        Object value = data == null ? null : data.get(key);
        return value == null ? null : String.valueOf(value).trim();
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);   // so the LWC shows our text, not "Script-thrown exception"
        return e;
    }
}
