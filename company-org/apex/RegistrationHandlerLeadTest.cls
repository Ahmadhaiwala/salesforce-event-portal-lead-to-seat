@IsTest
private class RegistrationHandlerLeadTest {
    @TestSetup
    static void setup() {
        insert new List<Event__c>{
            new Event__c(Name = 'Lead Test Open', Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Event__c(Name = 'Lead Test VIP',  Start_Date__c = Datetime.now().addDays(11), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = true),
            new Event__c(Name = 'Lead Test Full', Start_Date__c = Datetime.now().addDays(12), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false)
        };
    }

    private static Id eventId(String name) {
        return [SELECT Id FROM Event__c WHERE Name = :name].Id;
    }

    private static void makeFull(String name) {
        Event__c e = [SELECT Id FROM Event__c WHERE Name = :name];
        e.Remaining_Seats__c = 0;
        update e;
    }

    private static RegistrationHandler.CandidateInput input(String email, Id evId) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Lena';
        i.lastName = 'Leadtest';
        i.email = email;
        i.eventId = evId;
        return i;
    }

    private static Integer openLeads(String email) {
        return [SELECT COUNT() FROM Lead WHERE Email = :email AND IsConverted = false AND Status != 'Closed - Not Converted'];
    }

    @IsTest
    static void bookedPersonGetsNoOpenLead() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('booked@lead.test', eventId('Lead Test Open')));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(0, openLeads('booked@lead.test'));
    }

    @IsTest
    static void pendingRequestLeavesAnOpenLeadAndKeepsTheContact() {
        makeFull('Lead Test VIP');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('pending@lead.test', eventId('Lead Test VIP')));
        Assert.areEqual('PENDING', r.outcome);
        Assert.areEqual(1, openLeads('pending@lead.test'), 'an open lead is expected');
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'pending@lead.test'], 'the contact is still needed');
        Lead l = [SELECT Status, Description FROM Lead WHERE Email = 'pending@lead.test' AND IsConverted = false];
        Assert.areEqual('Open - Not Contacted', l.Status);
        Assert.isTrue(l.Description.contains('Lead Test VIP'));
    }

    @IsTest
    static void fullEventLeavesAnOpenLead() {
        makeFull('Lead Test Full');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('full@lead.test', eventId('Lead Test Full')));
        Assert.areEqual('FULL', r.outcome);
        Assert.areEqual(1, openLeads('full@lead.test'));
        Assert.areEqual(0, [SELECT COUNT() FROM Registration__c], 'no registration for a turned-away person');
    }

    @IsTest
    static void aSecondRequestDoesNotDuplicateTheOpenLead() {
        makeFull('Lead Test VIP');
        makeFull('Lead Test Full');
        RegistrationHandler.registerCandidate(input('twice@lead.test', eventId('Lead Test VIP')));
        RegistrationHandler.registerCandidate(input('twice@lead.test', eventId('Lead Test Full')));
        Assert.areEqual(1, openLeads('twice@lead.test'));
    }

    @IsTest
    static void gettingASeatClosesTheEarlierOpenLead() {
        makeFull('Lead Test Full');
        RegistrationHandler.registerCandidate(input('later@lead.test', eventId('Lead Test Full')));
        Assert.areEqual(1, openLeads('later@lead.test'));
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('later@lead.test', eventId('Lead Test Open')));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(0, openLeads('later@lead.test'), 'the lead should be closed once they have a seat');
    }

    @IsTest
    static void approvalClosesTheOpenLead() {
        makeFull('Lead Test VIP');
        RegistrationHandler.registerCandidate(input('approve@lead.test', eventId('Lead Test VIP')));
        Assert.areEqual(1, openLeads('approve@lead.test'));
        Registration__c reg = [SELECT Id FROM Registration__c WHERE Contact__r.Email = 'approve@lead.test' LIMIT 1];
        Test.startTest();
        reg.Status__c = 'Approved';
        update reg;
        Test.stopTest();
        Assert.areEqual(0, openLeads('approve@lead.test'), 'approving should close the lead');
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'approve@lead.test' AND Status = 'Closed - Not Converted']);
    }

    @IsTest
    static void rejectionKeepsTheOpenLead() {
        makeFull('Lead Test VIP');
        RegistrationHandler.registerCandidate(input('reject@lead.test', eventId('Lead Test VIP')));
        Registration__c reg = [SELECT Id FROM Registration__c WHERE Contact__r.Email = 'reject@lead.test' LIMIT 1];
        Test.startTest();
        reg.Status__c = 'Rejected';
        update reg;
        Test.stopTest();
        Assert.areEqual(1, openLeads('reject@lead.test'), 'a rejected person stays an open lead');
    }
}