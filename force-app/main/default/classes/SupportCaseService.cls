// "Get help": a visitor asks for support from the portal and a Case is made for the support team.
//
// The form sends an email, a topic, a message and (when it was opened from a ticket) the registration reference.
// This class:
//   - needs the visit pass from the security check, like booking, so a script cannot fill the queue,
//   - checks every field itself (the page's checks are only for the visitor's comfort),
//   - finds the Contact by that email (the newest one) and, when a reference came with it, the booking: the booking is
//     linked ONLY when it belongs to that email, so a guessed reference shows nothing and links nothing,
//   - sets the priority from the topic and how close the event is (see priorityFor),
//   - makes the Case with Origin = Web, runs the assignment rules, and returns the case number.
// A reference that matched no booking is still saved as typed (Registration Reference) so an agent can look into it.
// At most MAX_PER_DAY cases per email per day, so one address cannot flood the queue.
// "without sharing" and API 62.0 for the same guest-user reasons as RegistrationHandler.
public without sharing class SupportCaseService {

    public static final Integer MAX_PER_DAY = 5;
    public static final Integer MAX_MESSAGE = 3000;
    private static final Pattern EMAIL_PATTERN = Pattern.compile('^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)*\\.[A-Za-z]{2,}$');
    // must match the values of Case.Topic__c
    @TestVisible private static final Set<String> TOPICS = new Set<String>{
        'Payment', 'Booking change', 'Seat', 'Login', 'Website problem', 'Event question', 'Other'
    };

    public class CaseInput {
        @AuraEnabled public String email { get; set; }
        @AuraEnabled public String name { get; set; }
        @AuraEnabled public String topic { get; set; }
        @AuraEnabled public String message { get; set; }
        // the registration reference from the ticket; blank when the visitor came from the Help page
        @AuraEnabled public String ref { get; set; }
        // Not @AuraEnabled on purpose: the portal cannot set these, only server code can (SupportInboundEmail).
        // origin: where the request came from (default Web). subject: the case subject when it is not made from the message.
        public String origin { get; set; }
        public String subject { get; set; }
    }

    public class CaseResult {
        @AuraEnabled public String caseNumber;
        // true when the reference matched one of this email's bookings and the case is linked to it
        @AuraEnabled public Boolean linkedToBooking;
        // for server code that wants to attach more to the new case (not sent to the page)
        public Id caseId;
    }

    @AuraEnabled
    public static CaseResult createCase(CaseInput input, String visitPass) {
        try {
            String problem = TurnstileVerifier.checkVisit(visitPass);
            if (problem != null) {
                throw fail(problem);
            }
            return make(input);
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw fail('We could not send your request. Please try again.');
        }
    }

    public static CaseResult make(CaseInput input) {
        if (input == null) {
            throw fail('Tell us what you need help with.');
        }
        String email = input.email == null ? '' : input.email.trim().toLowerCase();
        if (!EMAIL_PATTERN.matcher(email).matches()) {
            throw fail('Enter a valid email address.');
        }
        if (String.isBlank(input.topic) || !TOPICS.contains(input.topic)) {
            throw fail('Choose what your request is about.');
        }
        String message = input.message == null ? '' : input.message.trim();
        if (message.length() < 5) {
            throw fail('Tell us a little more about the problem.');
        }
        if (message.length() > MAX_MESSAGE) {
            throw fail('Your message is too long. Please keep it under ' + MAX_MESSAGE + ' characters.');
        }
        if (overDailyLimit(email)) {
            throw fail('You have already sent several requests today. We are on them: please wait for our reply.');
        }

        String ref = String.isBlank(input.ref) ? null : input.ref.trim().left(40);
        // the booking, only when it is this email's own
        Opportunity booking = null;
        if (ref != null) {
            List<Opportunity> found = [
                SELECT Id, AccountId, Attendee__c, Event__r.Start_Date__c
                FROM Opportunity
                WHERE Registration_Ref__c = :ref AND Attendee__r.Email = :email
                LIMIT 1
            ];
            if (!found.isEmpty()) {
                booking = found[0];
            }
        }
        // the person: the booking's attendee, else the newest Contact with this email
        Contact person = null;
        if (booking != null && booking.Attendee__c != null) {
            person = [SELECT Id, AccountId, FirstName, LastName FROM Contact WHERE Id = :booking.Attendee__c];
        } else {
            List<Contact> byEmail = [
                SELECT Id, AccountId, FirstName, LastName FROM Contact WHERE Email = :email ORDER BY CreatedDate DESC LIMIT 1
            ];
            if (!byEmail.isEmpty()) {
                person = byEmail[0];
            }
        }
        Datetime eventStart = booking == null || booking.Event__r == null ? null : booking.Event__r.Start_Date__c;

        Case c = new Case(
            Origin = String.isBlank(input.origin) ? 'Web' : input.origin,
            Status = 'New',
            Priority = priorityFor(input.topic, eventStart, Datetime.now()),
            Subject = String.isNotBlank(input.subject)
                ? input.subject.trim().left(120)
                : (input.topic + ': ' + message.replaceAll('\\s+', ' ')).left(120),
            Description = message,
            Topic__c = input.topic,
            Registration_Ref__c = ref,
            Event_Date__c = eventStart,
            Booking__c = booking == null ? null : booking.Id,
            SuppliedEmail = email,
            SuppliedName = person != null
                ? ((person.FirstName == null ? '' : person.FirstName + ' ') + person.LastName).trim()
                : (String.isBlank(input.name) ? null : input.name.trim().left(80)),
            ContactId = person == null ? null : person.Id,
            AccountId = person == null ? null : person.AccountId
        );
        Database.DMLOptions opts = new Database.DMLOptions();
        opts.assignmentRuleHeader.useDefaultRule = true;
        opts.emailHeader.triggerAutoResponseEmail = true;
        c.setOptions(opts);
        insert c;

        Case made = [SELECT CaseNumber, OwnerId, Owner.Name FROM Case WHERE Id = :c.Id];
        CaseResult res = new CaseResult();
        res.caseNumber = made.CaseNumber;
        res.caseId = c.Id;
        confirmToCustomer(email, c.SuppliedName, made, input.topic, message);
        res.linkedToBooking = booking != null;
        return res;
    }

    // True when this email address has already sent MAX_PER_DAY requests today (one address cannot flood the queue).
    public static Boolean overDailyLimit(String email) {
        return [SELECT COUNT() FROM Case WHERE SuppliedEmail = :email AND CreatedDate = TODAY] >= MAX_PER_DAY;
    }

    // "We got your request, it is assigned to ...": goes out through EmailRelay (the Gmail relay), like the booking
    // emails, so it arrives. Never throws: an email problem must not lose the case.
    private static void confirmToCustomer(String email, String name, Case made, String topic, String message) {
        try {
            String owner = String.valueOf(made.OwnerId).startsWith('00G')
                ? 'our ' + made.Owner.Name + ' team'
                : made.Owner.Name;
            EmailTemplates.Built built = SupportEmails.caseReceived(name, made.CaseNumber, topic, owner, message);
            BookingEmails.deliver(email, built);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'SupportCaseService: could not send the confirmation email: ' + e.getMessage());
        }
    }

    // How urgent a request is. A payment problem is always High. Otherwise it depends on the event: one that starts
    // within the next 2 days (or began in the last day) is High, within a week is Medium. With no event to go by,
    // booking, seat and login problems are Medium and everything else is Low.
    @TestVisible
    private static String priorityFor(String topic, Datetime eventStart, Datetime now) {
        if (topic == 'Payment') {
            return 'High';
        }
        if (eventStart != null) {
            Decimal hours = (eventStart.getTime() - now.getTime()) / 3600000.0;
            if (hours >= -24 && hours <= 48) {
                return 'High';
            }
            if (hours > 48 && hours <= 168) {
                return 'Medium';
            }
        }
        if (topic == 'Booking change' || topic == 'Seat' || topic == 'Login' || topic == 'Website problem') {
            return 'Medium';
        }
        return 'Low';
    }

    private static AuraHandledException fail(String msg) {
        AuraHandledException e = new AuraHandledException(msg);
        e.setMessage(msg);
        return e;
    }
}
