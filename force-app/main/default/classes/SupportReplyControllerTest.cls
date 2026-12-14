@IsTest
private class SupportReplyControllerTest {

    @IsTest
    static void listsTheReplyTemplates() {
        System.assertEquals(3, SupportReplyController.getTemplates().size());
    }

    @IsTest
    static void rendersADraftAndLogsTheSentReply() {
        Case c = new Case(Subject = 'Payment help', SuppliedEmail = 'customer-test@example.com', Origin = 'Web');
        insert c;

        SupportReplyController.Draft d = SupportReplyController.getDraft(c.Id, 'Reply_Need_More_Info');
        System.assertEquals('customer-test@example.com', d.toAddress);
        System.assert(d.subject.contains('Payment help'), d.subject);
        System.assert(d.body.contains('Thank you'), d.body);

        Test.startTest();
        SupportReplyController.sendReply(c.Id, d.toAddress, d.subject, d.body);
        Test.stopTest();

        List<EmailMessage> logged = [SELECT ToAddress, Incoming FROM EmailMessage WHERE ParentId = :c.Id];
        System.assertEquals(1, logged.size());
        System.assertEquals('customer-test@example.com', logged[0].ToAddress);
        System.assertEquals(false, logged[0].Incoming);
    }

    @IsTest
    static void rejectsBadInput() {
        Case c = new Case(Subject = 'x', Origin = 'Web');
        insert c;
        try {
            SupportReplyController.sendReply(c.Id, 'not-an-email', 'S', 'B');
            System.assert(false, 'expected an error');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
        try {
            SupportReplyController.getDraft(c.Id, 'Some_Other_Template');
            System.assert(false, 'expected an error');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }
}
