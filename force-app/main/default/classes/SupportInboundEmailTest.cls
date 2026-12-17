/**
 * Tests for Email to Case: a new email becomes a routed case, a reply from the customer joins their case, strangers and
 * robots do not.
 */
@IsTest
private class SupportInboundEmailTest {

    @TestSetup
    static void setup() {
        Product2 later = new Product2(Name = 'Later Event', IsActive = true, Start_Date__c = Datetime.now().addDays(30),
            Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false);
        insert later;
        Contact mia = new Contact(FirstName = 'Mia', LastName = 'Mail', Email = 'mia@mail.test');
        insert mia;
        insert new Opportunity(Name = 'Mia booking', StageName = 'Closed Won', CloseDate = Date.today().addDays(30), Event__c = later.Id,
            Attendee__c = mia.Id, Seat_Count__c = 1, Registration_Status__c = 'Confirmed');
    }

    private static Messaging.InboundEmail mail(String fromAddress, String subject, String body) {
        Messaging.InboundEmail e = new Messaging.InboundEmail();
        e.fromAddress = fromAddress;
        e.fromName = 'Mia Mail';
        e.subject = subject;
        e.plainTextBody = body;
        e.toAddresses = new List<String>{ 'eventsupport@example.test' };
        e.headers = new List<Messaging.InboundEmail.Header>();
        return e;
    }

    private static void header(Messaging.InboundEmail e, String name, String value) {
        Messaging.InboundEmail.Header h = new Messaging.InboundEmail.Header();
        h.name = name;
        h.value = value;
        e.headers.add(h);
    }

    private static Messaging.InboundEmailResult send(Messaging.InboundEmail e) {
        return new SupportInboundEmail().handleInboundEmail(e, new Messaging.InboundEnvelope());
    }

    @IsTest
    static void aNewEmailBecomesARoutedCaseLinkedToThePersonAndTheBooking() {
        String ref = [SELECT Registration_Ref__c FROM Opportunity].Registration_Ref__c;
        Messaging.InboundEmailResult r = send(mail(' MIA@mail.test ', 'Money taken twice',
            'Hello, I was charged twice for ' + ref.toLowerCase() + ' please help.'));
        Assert.isTrue(r.success);
        Case c = [
            SELECT Origin, Status, Priority, Topic__c, Subject, Description, SuppliedEmail, ContactId, Booking__c, Registration_Ref__c, OwnerId
            FROM Case
        ];
        Assert.areEqual('Email', c.Origin);
        Assert.areEqual('Payment', c.Topic__c);
        Assert.areEqual('High', c.Priority);
        Assert.areEqual('Money taken twice', c.Subject);
        Assert.areEqual('mia@mail.test', c.SuppliedEmail);
        Assert.areEqual(ref, c.Registration_Ref__c);
        Assert.isNotNull(c.Booking__c, 'the booking belongs to the sender, so it is linked');
        Assert.isNotNull(c.ContactId);
        Assert.areEqual([SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = 'Payments_Support'].Id, c.OwnerId, 'the assignment rule routed it by topic');
        EmailMessage m = [SELECT Incoming, FromAddress, Subject, ToAddress, TextBody FROM EmailMessage WHERE ParentId = :c.Id AND Incoming = true];
        Assert.isTrue(m.Incoming);
        Assert.areEqual('mia@mail.test', m.FromAddress);
        Assert.isTrue(m.TextBody.contains('charged twice'));
    }

    @IsTest
    static void aBookingOfSomeoneElseIsNotLinked() {
        String ref = [SELECT Registration_Ref__c FROM Opportunity].Registration_Ref__c;
        send(mail('stranger@mail.test', 'About ' + ref, 'I want to see this booking please.'));
        Case c = [SELECT Booking__c, Registration_Ref__c FROM Case];
        Assert.isNull(c.Booking__c);
        Assert.areEqual(ref, c.Registration_Ref__c, 'kept as typed so an agent can look into it');
    }

    @IsTest
    static void aReplyFromTheCustomerJoinsTheirCaseAndPutsItBackToWorking() {
        send(mail('mia@mail.test', 'Seat problem', 'My seat is not on the ticket.'));
        Case first = [SELECT Id, CaseNumber FROM Case];
        update new Case(Id = first.Id, Status = 'Waiting on customer');

        send(mail('mia@mail.test', 'Re: Seat problem [' + first.CaseNumber + ']', 'Here is a screenshot.'));

        Assert.areEqual(1, [SELECT COUNT() FROM Case], 'no second case');
        Assert.areEqual('Working', [SELECT Status FROM Case WHERE Id = :first.Id].Status);
        Assert.areEqual(2, [SELECT COUNT() FROM EmailMessage WHERE ParentId = :first.Id AND Incoming = true]);
    }

    @IsTest
    static void aReplyUsingTheWordsOfOurConfirmationEmailAlsoMatches() {
        send(mail('mia@mail.test', 'Login problem', 'I cannot sign in.'));
        Case first = [SELECT Id, CaseNumber FROM Case];
        send(mail('mia@mail.test', 'Re: We got your request: case ' + first.CaseNumber, 'Still stuck.'));
        Assert.areEqual(1, [SELECT COUNT() FROM Case]);
        Assert.areEqual(2, [SELECT COUNT() FROM EmailMessage WHERE ParentId = :first.Id AND Incoming = true]);
    }

    @IsTest
    static void someoneElseQuotingTheCaseNumberStartsTheirOwnCase() {
        send(mail('mia@mail.test', 'Seat problem', 'My seat is not on the ticket.'));
        Case first = [SELECT Id, CaseNumber FROM Case];
        send(mail('other@mail.test', 'Re: [' + first.CaseNumber + ']', 'I am not the customer.'));
        Assert.areEqual(2, [SELECT COUNT() FROM Case]);
        Assert.areEqual(1, [SELECT COUNT() FROM EmailMessage WHERE ParentId = :first.Id AND Incoming = true], 'nothing was added to the first case');
    }

    @IsTest
    static void aReplyToAClosedCaseOpensANewCaseLinkedToIt() {
        send(mail('mia@mail.test', 'Seat problem', 'My seat is not on the ticket.'));
        Case first = [SELECT Id, CaseNumber FROM Case];
        update new Case(Id = first.Id, Status = 'Closed');

        send(mail('mia@mail.test', 'Re: Seat problem [' + first.CaseNumber + ']', 'It happened again.'));

        Assert.areEqual(2, [SELECT COUNT() FROM Case]);
        Case again = [SELECT ParentId, Origin FROM Case WHERE Id != :first.Id];
        Assert.areEqual(first.Id, again.ParentId);
        Assert.areEqual('Email', again.Origin);
    }

    @IsTest
    static void automaticAndRobotMailIsIgnored() {
        Messaging.InboundEmail outOfOffice = mail('mia@mail.test', 'Out of office', 'I am away until Monday.');
        header(outOfOffice, 'Auto-Submitted', 'auto-replied');
        Messaging.InboundEmail newsletter = mail('news@mail.test', 'Weekly news', 'Buy things.');
        header(newsletter, 'Precedence', 'bulk');
        Messaging.InboundEmail noReply = mail('no-reply@mail.test', 'Your receipt', 'Thanks.');
        Messaging.InboundEmail bounce = mail('mailer-daemon@mail.test', 'Delivery failure', 'Could not deliver.');
        Messaging.InboundEmail ourselves = mail(Label.Support_Reply_Sender_Address, 'Re: our own mail', 'Loop.');
        for (Messaging.InboundEmail e : new List<Messaging.InboundEmail>{ outOfOffice, newsletter, noReply, bounce, ourselves }) {
            Assert.isTrue(send(e).success);
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Case]);
    }

    @IsTest
    static void aNormalAutoSubmittedNoHeaderIsStillHandled() {
        Messaging.InboundEmail e = mail('mia@mail.test', 'Event question', 'Is there parking at the venue?');
        header(e, 'Auto-Submitted', 'no');
        send(e);
        Assert.areEqual(1, [SELECT COUNT() FROM Case]);
    }

    @IsTest
    static void aSenderOverTheDailyLimitAddsToTheirLatestOpenCase() {
        for (Integer i = 0; i < SupportCaseService.MAX_PER_DAY; i++) {
            send(mail('mia@mail.test', 'Question number ' + i, 'Is there parking at the venue?'));
        }
        Assert.areEqual(SupportCaseService.MAX_PER_DAY, [SELECT COUNT() FROM Case]);
        send(mail('mia@mail.test', 'One more question', 'And is there food?'));
        Assert.areEqual(SupportCaseService.MAX_PER_DAY, [SELECT COUNT() FROM Case], 'no extra case');
        Assert.areEqual(SupportCaseService.MAX_PER_DAY + 1, [SELECT COUNT() FROM EmailMessage WHERE Incoming = true]);
    }

    @IsTest
    static void anEmailWithOnlyHtmlIsReadAsText() {
        Messaging.InboundEmail e = mail('mia@mail.test', 'Website problem', null);
        e.plainTextBody = null;
        e.htmlBody = '<html><style>p{color:red}</style><body><p>The website shows an <b>error</b></p><p>every time&nbsp;I try.</p></body></html>';
        send(e);
        Case c = [SELECT Description, Topic__c FROM Case];
        Assert.isTrue(c.Description.contains('The website shows an error'), c.Description);
        Assert.isFalse(c.Description.contains('<'));
        Assert.isFalse(c.Description.contains('color:red'));
        Assert.areEqual('Website problem', c.Topic__c);
    }

    @IsTest
    static void aVeryShortEmailUsesItsSubjectAsTheMessage() {
        send(mail('mia@mail.test', 'Where is my ticket', 'hi'));
        Case c = [SELECT Description, Subject FROM Case];
        Assert.areEqual('Where is my ticket', c.Description);
    }

    @IsTest
    static void attachmentsAreSavedOnTheCase() {
        Messaging.InboundEmail e = mail('mia@mail.test', 'Seat problem', 'See the attached picture.');
        Messaging.InboundEmail.BinaryAttachment a = new Messaging.InboundEmail.BinaryAttachment();
        a.fileName = 'seat.png';
        a.body = Blob.valueOf('not really a picture');
        e.binaryAttachments = new List<Messaging.InboundEmail.BinaryAttachment>{ a };
        send(e);
        Id caseId = [SELECT Id FROM Case].Id;
        Assert.areEqual(1, [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :caseId]);
    }

    @IsTest
    static void anEmptyOrInvalidSenderIsDroppedWithoutBouncing() {
        Assert.isTrue(send(mail('', 'No sender', 'Nobody sent this.')).success);
        Assert.areEqual(0, [SELECT COUNT() FROM Case]);
        Assert.isTrue(send(mail('not-an-email', 'Bad sender', 'The address is not valid.')).success, 'dropped, not bounced');
        Assert.areEqual(0, [SELECT COUNT() FROM Case]);
    }

    @IsTest
    static void topicsAreGuessedFromTheWords() {
        Assert.areEqual('Payment', SupportInboundEmail.topicFor('Refund please', ''));
        Assert.areEqual('Login', SupportInboundEmail.topicFor('Cannot sign in', 'password reset'));
        Assert.areEqual('Seat', SupportInboundEmail.topicFor('', 'my seat number is wrong'));
        Assert.areEqual('Booking change', SupportInboundEmail.topicFor('Cancel my booking', ''));
        Assert.areEqual('Website problem', SupportInboundEmail.topicFor('The page shows an error', ''));
        Assert.areEqual('Event question', SupportInboundEmail.topicFor('Where is the venue', ''));
        Assert.areEqual('Other', SupportInboundEmail.topicFor('Hello', 'good morning'));
    }

    @IsTest
    static void subjectsAndReferencesAreCleaned() {
        Assert.areEqual('Money taken twice', SupportInboundEmail.cleanSubject('RE: Fwd: re: Money taken twice'));
        Assert.isNull(SupportInboundEmail.cleanSubject('Re: '));
        Assert.areEqual('REG-0042', SupportInboundEmail.refIn('my booking reg-0042 is wrong'));
        Assert.isNull(SupportInboundEmail.refIn('no reference here'));
    }
}
