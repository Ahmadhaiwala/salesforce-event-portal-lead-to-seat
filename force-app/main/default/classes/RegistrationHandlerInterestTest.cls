@IsTest
private class RegistrationHandlerInterestTest {
    @TestSetup
    static void setup() {
        insert new List<Product2>{
            new Product2(Name = 'Interest Open',   IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Interest Full',   IsActive = true, Start_Date__c = Datetime.now().addDays(11), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Interest Full 2', IsActive = true, Start_Date__c = Datetime.now().addDays(12), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Interest VIP',    IsActive = true, Start_Date__c = Datetime.now().addDays(13), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = true)
        };
    }

    private static Id eventId(String name) {
        return [SELECT Id FROM Product2 WHERE Name = :name].Id;
    }

    private static void makeFull(String name) {
        Product2 e = [SELECT Id FROM Product2 WHERE Name = :name];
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
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity WHERE Registration_Status__c IN ('Confirmed', 'Pending Approval')], 'nothing is booked');
        Lead l = [SELECT Company, Phone, Title, FirstName, LastName, Status, IsConverted, Description FROM Lead WHERE Email = 'new@interest.test'];
        Assert.isFalse(l.IsConverted);
        Assert.areEqual('Acme Labs', l.Company);
        Assert.areEqual('9876543210', l.Phone);
        Assert.areEqual('Analyst', l.Title);
        Assert.areEqual('Ira', l.FirstName);
        Assert.areEqual('Open - Not Contacted', l.Status);
        Assert.isTrue(l.Description.contains('Interested in: Interest Full'));
        Opportunity o = [SELECT StageName, Registration_Status__c, Event__c, Loss_Reason__c FROM Opportunity WHERE Id = :r.opportunityId];
        Assert.areEqual('Closed Lost', o.StageName);
        Assert.areEqual('Event Full', o.Loss_Reason__c);
        Assert.areEqual('Interest List', o.Registration_Status__c);
        Assert.areEqual(eventId('Interest Full'), o.Event__c);
    }

    @IsTest
    static void companyFallsBackWhenBlank() {
        makeFull('Interest Full');
        RegistrationHandler.CandidateInput i = input('blank@interest.test', eventId('Interest Full'));
        i.company = '';
        RegistrationHandler.registerCandidate(i);
        Assert.areEqual('Ira Interest (Individual)', [SELECT Company FROM Lead WHERE Email = 'blank@interest.test'].Company);
    }

    @IsTest
    static void individualIgnoresTheCompanyText() {
        makeFull('Interest Full');
        RegistrationHandler.CandidateInput i = input('indiv@interest.test', eventId('Interest Full'));
        i.accountType = 'Individual';   // company is still 'Acme Labs' from input()
        RegistrationHandler.registerCandidate(i);
        Assert.areEqual('Ira Interest (Individual)', [SELECT Company FROM Lead WHERE Email = 'indiv@interest.test'].Company);
    }

    @IsTest
    static void existingContactGetsNoLead() {
        // a Contact is matched on email, name AND account: the form says company 'Acme Labs'
        Account acme = new Account(Name = 'Acme Labs');
        insert acme;
        Contact c = new Contact(FirstName = 'Ira', LastName = 'Interest', Email = 'known@interest.test', AccountId = acme.Id);
        insert c;
        makeFull('Interest Full');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('known@interest.test', eventId('Interest Full')));
        Assert.isTrue(r.interestRecorded);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email = 'known@interest.test'], 'a contact must not also become a lead');
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Attendee__c = :c.Id AND Registration_Status__c = 'Interest List' AND StageName = 'Closed Lost'],
            'the interest is kept on an Interest List opportunity for the contact');
    }

    @IsTest
    static void sameEventTwiceIsListedOnce() {
        makeFull('Interest Full');
        RegistrationHandler.registerCandidate(input('twice@interest.test', eventId('Interest Full')));
        RegistrationHandler.RegistrationResult second = RegistrationHandler.registerCandidate(input('twice@interest.test', eventId('Interest Full')));
        Assert.isTrue(second.message.contains('already on the interest list'));
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'twice@interest.test']);
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Event__c = :eventId('Interest Full') AND Registration_Status__c = 'Interest List']);
        String d = [SELECT Description FROM Lead WHERE Email = 'twice@interest.test'].Description;
        Assert.areEqual(1, d.countMatches('Interested in: Interest Full'), 'the event appears once');
    }

    @IsTest
    static void aKnownContactTwiceIsListedOnce() {
        Account acme = new Account(Name = 'Acme Labs');
        insert acme;
        insert new Contact(FirstName = 'Ira', LastName = 'Interest', Email = 'again@interest.test', AccountId = acme.Id);
        makeFull('Interest Full');
        RegistrationHandler.registerCandidate(input('again@interest.test', eventId('Interest Full')));
        RegistrationHandler.RegistrationResult second = RegistrationHandler.registerCandidate(input('again@interest.test', eventId('Interest Full')));
        Assert.isTrue(second.message.contains('already on the interest list'));
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Event__c = :eventId('Interest Full') AND Registration_Status__c = 'Interest List']);
    }

    @IsTest
    static void differentEventsEachMakeTheirOwnLeadAndNothingIsMerged() {
        makeFull('Interest Full');
        makeFull('Interest Full 2');
        RegistrationHandler.registerCandidate(input('multi@interest.test', eventId('Interest Full')));
        RegistrationHandler.registerCandidate(input('multi@interest.test', eventId('Interest Full 2')));
        Assert.areEqual(2, [SELECT COUNT() FROM Lead WHERE Email = 'multi@interest.test'], 'a Lead per interest: merging is done by hand');
        for (Lead l : [SELECT Description FROM Lead WHERE Email = 'multi@interest.test']) {
            Assert.areEqual(1, l.Description.countMatches('Interested in:'), 'each Lead holds just its own event');
        }
    }

    @IsTest
    static void anEventThatTakesSpecialRequestsStillGoesToApproval() {
        makeFull('Interest VIP');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('vip@interest.test', eventId('Interest VIP')));
        Assert.areEqual('PENDING', r.outcome);
        Assert.isTrue(r.interestRecorded != true, 'the interest list is only for events that do not take special requests');
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Event__c = :eventId('Interest VIP') AND Registration_Status__c = 'Pending Approval']);
    }
}
