@IsTest
private class RegistrationHandlerAccountTest {
    @TestSetup
    static void setup() {
        insert new Product2(Name = 'Account Test Open', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false);
    }

    private static RegistrationHandler.CandidateInput input(String first, String last, String email, String company) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = first;
        i.lastName = last;
        i.email = email;
        i.company = company;
        i.eventId = [SELECT Id FROM Product2 WHERE Name = 'Account Test Open'].Id;
        return i;
    }

    @IsTest
    static void sameCompanyReusesOneAccount() {
        RegistrationHandler.registerCandidate(input('Ann', 'One', 'ann@acct.test', 'Acme Reuse Ltd'));
        RegistrationHandler.registerCandidate(input('Bob', 'Two', 'bob@acct.test', 'Acme Reuse Ltd'));
        Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE Name = 'Acme Reuse Ltd']);
        Assert.areEqual(2, [SELECT COUNT() FROM Contact WHERE Account.Name = 'Acme Reuse Ltd']);
    }

    @IsTest
    static void noCompanyGetsOwnAccountEachTime() {
        RegistrationHandler.registerCandidate(input('Cy', 'Same', 'cy@acct.test', null));
        RegistrationHandler.registerCandidate(input('Di', 'Same', 'di@acct.test', null));
        Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE Name = 'Cy Same (Individual)']);
        Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE Name = 'Di Same (Individual)']);
    }

    @IsTest
    static void individualGetsAPersonalAccountEvenIfACompanyWasTyped() {
        RegistrationHandler.CandidateInput i = input('Flo', 'Solo', 'flo@acct.test', 'Ignored Co');
        i.accountType = 'Individual';
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(i);
        Assert.areEqual('Flo Solo (Individual)', [SELECT Account.Name FROM Opportunity WHERE Id = :r.opportunityId].Account.Name);
        Assert.areEqual(0, [SELECT COUNT() FROM Account WHERE Name = 'Ignored Co']);
    }

    @IsTest
    static void twoIndividualsNeverShareAnAccount() {
        RegistrationHandler.CandidateInput a = input('Gus', 'Alone', 'gus@acct.test', null);
        a.accountType = 'Individual';
        RegistrationHandler.CandidateInput b = input('Gus', 'Alone', 'gus2@acct.test', null);
        b.accountType = 'Individual';
        RegistrationHandler.registerCandidate(a);
        RegistrationHandler.registerCandidate(b);
        Assert.areEqual(2, [SELECT COUNT() FROM Account WHERE Name = 'Gus Alone (Individual)']);
    }

    @IsTest
    static void companyTypeUsesAndReusesTheNamedAccount() {
        RegistrationHandler.CandidateInput a = input('Hal', 'One', 'hal@acct.test', 'Typed Co');
        a.accountType = 'Company';
        RegistrationHandler.CandidateInput b = input('Ida', 'Two', 'ida@acct.test', 'Typed Co');
        b.accountType = 'Company';
        RegistrationHandler.registerCandidate(a);
        RegistrationHandler.registerCandidate(b);
        Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE Name = 'Typed Co']);
    }

    @IsTest
    static void theBookingIsLinkedToTheAttendeeAndTheirAccount() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('Eve', 'Linked', 'eve@acct.test', 'Linked Co'));
        Opportunity o = [SELECT AccountId, Attendee__r.Email, Account.Name FROM Opportunity WHERE Id = :r.opportunityId];
        Assert.areEqual('eve@acct.test', o.Attendee__r.Email);
        Assert.areEqual('Linked Co', o.Account.Name);
    }
}
