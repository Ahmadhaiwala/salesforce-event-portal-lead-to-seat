@IsTest
private class RegistrationHandlerInterestTest {
    @TestSetup
    static void setup() {
        insert new List<Event__c>{
            new Event__c(Name = 'Interest Open',   Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Event__c(Name = 'Interest Full',   Start_Date__c = Datetime.now().addDays(11), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Event__c(Name = 'Interest Full 2', Start_Date__c = Datetime.now().addDays(12), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Event__c(Name = 'Interest VIP',    Start_Date__c = Datetime.now().addDays(13), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = true)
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
        i.firstName = 'Ira';
        i.lastName = 'Interest';
        i.email = email;
        i.eventId = evId;
        i.phone = '9876543210';
        i.jobTitle = 'Analyst';
        i.company = 'Acme Labs';
        i.qualification = 'BSc';
        i.yearsOfExperience = 2;
        return i;
    }

    @IsTest
    static void newPersonBecomesALeadWithAllDetailsAndIsNotAContact() {
        makeFull('Interest Full');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('new@interest.test', eventId('Interest Full')));
        Assert.areEqual('FULL', r.outcome);
        Assert.isTrue(r.interestRecorded);
        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE Email = 'new@interest.test'], 'must not be converted to a contact');
        Assert.areEqual(0, [SELECT COUNT() FROM Registration__c], 'nothing is registered');
        Lead l = [SELECT Company, Phone, Title, FirstName, LastName, Status, IsConverted, Description FROM Lead WHERE Email = 'new@interest.test'];
        Assert.isFalse(l.IsConverted);
        Assert.areEqual('Acme Labs', l.Company);
        Assert.areEqual('9876543210', l.Phone);
        Assert.areEqual('Analyst', l.Title);
        Assert.areEqual('Ira', l.FirstName);
        Assert.areEqual('Open - Not Contacted', l.Status);
        Assert.isTrue(l.Description.contains('Interested in: Interest Full'));
        Assert.areEqual('Closed Lost', [SELECT StageName FROM Opportunity WHERE Id = :r.opportunityId].StageName);
    }

    @IsTest
    static void companyFallsBackWhenBlank() {
        makeFull('Interest Full');
        RegistrationHandler.CandidateInput i = input('blank@interest.test', eventId('Interest Full'));
        i.company = '';
        RegistrationHandler.registerCandidate(i);
        Assert.areEqual('Interest (Individual)', [SELECT Company FROM Lead WHERE Email = 'blank@interest.test'].Company);
    }

    @IsTest
    static void existingContactGetsNoLead() {
        Contact c = new Contact(FirstName = 'Ira', LastName = 'Interest', Email = 'known@interest.test');
        insert c;
        makeFull('Interest Full');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('known@interest.test', eventId('Interest Full')));
        Assert.isTrue(r.interestRecorded);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email = 'known@interest.test'], 'a contact must not also become a lead');
        Assert.areEqual(1, [SELECT COUNT() FROM OpportunityContactRole WHERE ContactId = :c.Id AND Opportunity.StageName = 'Closed Lost'],
            'the interest is kept on a Closed Lost opportunity for the contact');
    }

    @IsTest
    static void sameEventTwiceIsListedOnce() {
        makeFull('Interest Full');
        RegistrationHandler.registerCandidate(input('twice@interest.test', eventId('Interest Full')));
        RegistrationHandler.RegistrationResult second = RegistrationHandler.registerCandidate(input('twice@interest.test', eventId('Interest Full')));
        Assert.isTrue(second.message.contains('already on the interest list'));
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'twice@interest.test']);
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Name LIKE '%Interest Full']);
        String d = [SELECT Description FROM Lead WHERE Email = 'twice@interest.test'].Description;
        Assert.areEqual(1, d.countMatches('Interested in: Interest Full'), 'the event appears once');
    }

    @IsTest
    static void differentEventsAreAddedToTheSameLead() {
        makeFull('Interest Full');
        makeFull('Interest Full 2');
        RegistrationHandler.registerCandidate(input('multi@interest.test', eventId('Interest Full')));
        RegistrationHandler.registerCandidate(input('multi@interest.test', eventId('Interest Full 2')));
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'multi@interest.test'], 'one lead, many interests');
        String d = [SELECT Description FROM Lead WHERE Email = 'multi@interest.test'].Description;
        Assert.isTrue(d.contains('Interested in: Interest Full'));
        Assert.isTrue(d.contains('Interested in: Interest Full 2'));
    }

    @IsTest
    static void anEventThatTakesSpecialRequestsStillGoesToApproval() {
        makeFull('Interest VIP');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('vip@interest.test', eventId('Interest VIP')));
        Assert.areEqual('PENDING', r.outcome);
        Assert.isTrue(r.interestRecorded != true, 'the interest list is only for events that do not take special requests');
        Assert.areEqual(1, [SELECT COUNT() FROM Registration__c WHERE Event__c = :eventId('Interest VIP')]);
    }
}