/**
 * Tests for "Get help": a visitor's request becomes a Case, linked to the right person and booking, with a priority
 * that follows the topic and how close the event is.
 */
@IsTest
private class SupportCaseServiceTest {

    @TestSetup
    static void setup() {
        Product2 soon = new Product2(Name = 'Soon Event', IsActive = true, Start_Date__c = Datetime.now().addHours(20),
            Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false);
        Product2 later = new Product2(Name = 'Later Event', IsActive = true, Start_Date__c = Datetime.now().addDays(30),
            Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false);
        insert new List<Product2>{ soon, later };
        Contact mia = new Contact(FirstName = 'Mia', LastName = 'Help', Email = 'mia@help.test');
        Contact ned = new Contact(FirstName = 'Ned', LastName = 'Other', Email = 'ned@help.test');
        insert new List<Contact>{ mia, ned };
        insert new List<Opportunity>{
            new Opportunity(Name = 'Mia soon', StageName = 'Closed Won', CloseDate = Date.today().addDays(1), Event__c = soon.Id,
                Attendee__c = mia.Id, Seat_Count__c = 1, Registration_Status__c = 'Confirmed'),
            new Opportunity(Name = 'Mia later', StageName = 'Closed Won', CloseDate = Date.today().addDays(30), Event__c = later.Id,
                Attendee__c = mia.Id, Seat_Count__c = 1, Registration_Status__c = 'Confirmed'),
            new Opportunity(Name = 'Ned later', StageName = 'Closed Won', CloseDate = Date.today().addDays(30), Event__c = later.Id,
                Attendee__c = ned.Id, Seat_Count__c = 1, Registration_Status__c = 'Confirmed')
        };
    }

    private static String refOf(String name) {
        return [SELECT Registration_Ref__c FROM Opportunity WHERE Name = :name].Registration_Ref__c;
    }

    private static SupportCaseService.CaseInput input(String email, String topic, String message, String ref) {
        SupportCaseService.CaseInput i = new SupportCaseService.CaseInput();
        i.email = email;
        i.topic = topic;
        i.message = message;
        i.ref = ref;
        return i;
    }

    @IsTest
    static void aRequestFromATicketIsLinkedToThePersonAndTheBooking() {
        SupportCaseService.CaseResult res = SupportCaseService.createCase(
            input(' MIA@help.test ', 'Seat', 'My seat is not showing on my ticket.', refOf('Mia later')), null);
        Assert.isNotNull(res.caseNumber);
        Assert.isTrue(res.linkedToBooking);
        Case c = [
            SELECT Origin, Status, Priority, Subject, Topic__c, Booking__c, Registration_Ref__c, Event_Date__c, ContactId, SuppliedEmail, Booking__r.Name
            FROM Case WHERE CaseNumber = :res.caseNumber
        ];
        Assert.areEqual('Web', c.Origin);
        Assert.areEqual('New', c.Status);
        Assert.areEqual('Seat', c.Topic__c);
        Assert.areEqual('Mia later', c.Booking__r.Name);
        Assert.areEqual(refOf('Mia later'), c.Registration_Ref__c);
        Assert.isNotNull(c.Event_Date__c);
        Assert.areEqual('mia@help.test', c.SuppliedEmail);
        Assert.areEqual([SELECT Id FROM Contact WHERE Email = 'mia@help.test'].Id, c.ContactId);
        Assert.areEqual('Medium', c.Priority, 'a seat problem for an event a month away');
        Assert.isTrue(c.Subject.startsWith('Seat: '));
    }

    @IsTest
    static void aRequestWithoutAReferenceIsStillLinkedToThePerson() {
        SupportCaseService.CaseResult res = SupportCaseService.createCase(
            input('ned@help.test', 'Event question', 'Is there parking at the venue?', null), null);
        Assert.isFalse(res.linkedToBooking);
        Case c = [SELECT Booking__c, ContactId, Priority FROM Case WHERE CaseNumber = :res.caseNumber];
        Assert.isNull(c.Booking__c);
        Assert.isNotNull(c.ContactId);
        Assert.areEqual('Low', c.Priority);
    }

    @IsTest
    static void aReferenceThatBelongsToSomeoneElseLinksNothingButIsKept() {
        String neds = refOf('Ned later');
        SupportCaseService.CaseResult res = SupportCaseService.createCase(
            input('mia@help.test', 'Other', 'I think this booking is mine.', neds), null);
        Assert.isFalse(res.linkedToBooking, 'a guessed reference must not expose or link another person\'s booking');
        Case c = [SELECT Booking__c, Registration_Ref__c, Event_Date__c FROM Case WHERE CaseNumber = :res.caseNumber];
        Assert.isNull(c.Booking__c);
        Assert.isNull(c.Event_Date__c);
        Assert.areEqual(neds, c.Registration_Ref__c, 'kept as typed so an agent can look into it');
    }

    @IsTest
    static void anUnknownEmailStillMakesACaseWithTheNameTheyGave() {
        SupportCaseService.CaseInput i = input('stranger@help.test', 'Login', 'I cannot log in to the site.', null);
        i.name = 'Sam Stranger';
        SupportCaseService.CaseResult res = SupportCaseService.createCase(i, null);
        Case c = [SELECT ContactId, SuppliedName, Priority FROM Case WHERE CaseNumber = :res.caseNumber];
        Assert.isNull(c.ContactId);
        Assert.areEqual('Sam Stranger', c.SuppliedName);
        Assert.areEqual('Medium', c.Priority);
    }

    @IsTest
    static void priorityFollowsTheTopicAndHowCloseTheEventIs() {
        Datetime now = Datetime.now();
        Assert.areEqual('High', SupportCaseService.priorityFor('Payment', null, now), 'payments are always high');
        Assert.areEqual('High', SupportCaseService.priorityFor('Payment', now.addDays(90), now));
        Assert.areEqual('High', SupportCaseService.priorityFor('Other', now.addHours(20), now), 'event within 2 days');
        Assert.areEqual('High', SupportCaseService.priorityFor('Other', now.addHours(-5), now), 'event began today');
        Assert.areEqual('Medium', SupportCaseService.priorityFor('Other', now.addDays(5), now), 'event within a week');
        Assert.areEqual('Low', SupportCaseService.priorityFor('Other', now.addDays(30), now));
        Assert.areEqual('Low', SupportCaseService.priorityFor('Event question', null, now));
        Assert.areEqual('Medium', SupportCaseService.priorityFor('Seat', null, now));
        Assert.areEqual('Medium', SupportCaseService.priorityFor('Booking change', now.addDays(30), now));
    }

    @IsTest
    static void aBookingForAnEventTomorrowMakesAHighPriorityCase() {
        SupportCaseService.CaseResult res = SupportCaseService.createCase(
            input('mia@help.test', 'Booking change', 'Can I move my seat?', refOf('Mia soon')), null);
        Assert.areEqual('High', [SELECT Priority FROM Case WHERE CaseNumber = :res.caseNumber].Priority);
    }

    @IsTest
    static void badInputIsRefusedAndMakesNoCase() {
        String[] bad = new String[]{ null, 'not-an-email', '' };
        for (String e : bad) {
            assertRefused(input(e, 'Seat', 'A real message here', null));
        }
        assertRefused(input('mia@help.test', null, 'A real message here', null));
        assertRefused(input('mia@help.test', 'Made up topic', 'A real message here', null));
        assertRefused(input('mia@help.test', 'Seat', '   ', null));
        assertRefused(input('mia@help.test', 'Seat', 'hey', null));
        assertRefused(input('mia@help.test', 'Seat', 'x'.repeat(SupportCaseService.MAX_MESSAGE + 1), null));
        assertRefused(null);
        Assert.areEqual(0, [SELECT COUNT() FROM Case]);
    }

    @IsTest
    static void oneEmailCannotFloodTheQueue() {
        for (Integer n = 0; n < SupportCaseService.MAX_PER_DAY; n++) {
            SupportCaseService.createCase(input('mia@help.test', 'Other', 'Question number ' + n, null), null);
        }
        assertRefused(input('mia@help.test', 'Other', 'One more question', null));
        Assert.areEqual(SupportCaseService.MAX_PER_DAY, [SELECT COUNT() FROM Case]);
    }

    @IsTest
    static void theCustomerIsEmailedThatTheirRequestWasReceivedAndAssigned() {
        Test.startTest();
        SupportCaseService.CaseResult res = SupportCaseService.createCase(
            input('mia@help.test', 'Payment', 'I paid but my ticket email never came.', null), null);
        Integer sent = Limits.getEmailInvocations();
        Test.stopTest();
        Assert.isNotNull(res.caseNumber);
        Assert.areEqual(1, sent, 'one confirmation email');
    }

    @IsTest
    static void theConfirmationNamesTheCaseAndWhoHasIt() {
        EmailTemplates.Built b = SupportEmails.caseReceived('Mia Help', '00001234', 'Payment', 'our Payments Support team', 'Paid twice <b>please</b>');
        Assert.isTrue(b.subject.contains('00001234'), b.subject);
        Assert.isTrue(b.text.contains('Hi Mia,') && b.text.contains('our Payments Support team'), b.text);
        Assert.isTrue(b.html.contains('00001234') && b.html.contains('our Payments Support team'));
        Assert.isFalse(b.html.contains('<b>please</b>'), 'the visitor\'s text is escaped');
    }

    private static void assertRefused(SupportCaseService.CaseInput i) {
        try {
            SupportCaseService.createCase(i, null);
            Assert.fail('the request should have been refused');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e.getMessage());
        }
    }
}
