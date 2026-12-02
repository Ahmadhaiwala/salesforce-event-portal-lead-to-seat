// Accounts follow the event: the same company on the same event shares one Account,
// the same company on another event gets its own.
@IsTest
private class RegistrationHandlerAccountTest {
    @TestSetup
    static void setup() {
        insert new List<Product2>{
            new Product2(Name = 'Account Test Open',  IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Account Test Other', IsActive = true, Start_Date__c = Datetime.now().addDays(11), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false)
        };
    }

    private static RegistrationHandler.CandidateInput input(String first, String last, String email, String company, String eventName) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = first;
        i.lastName = last;
        i.email = email;
        i.company = company;
        i.eventId = [SELECT Id FROM Product2 WHERE Name = :eventName].Id;
        return i;
    }

    @IsTest
    static void sameCompanyOnTheSameEventReusesOneAccount() {
        RegistrationHandler.registerCandidate(input('Ann', 'One', 'ann@acct.test', 'Acme Reuse Ltd', 'Account Test Open'));
        RegistrationHandler.registerCandidate(input('Bob', 'Two', 'bob@acct.test', 'Acme Reuse Ltd', 'Account Test Open'));
        Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE Name = 'Acme Reuse Ltd']);
        Assert.areEqual(2, [SELECT COUNT() FROM Contact WHERE Account.Name = 'Acme Reuse Ltd']);
    }

    @IsTest
    static void sameCompanyOnAnotherEventGetsItsOwnAccount() {
        RegistrationHandler.registerCandidate(input('Ann', 'One', 'ann@acct.test', 'Acme Split Ltd', 'Account Test Open'));
        RegistrationHandler.registerCandidate(input('Bob', 'Two', 'bob@acct.test', 'Acme Split Ltd', 'Account Test Other'));
        Assert.areEqual(2, [SELECT COUNT() FROM Account WHERE Name = 'Acme Split Ltd'], 'one Account per event');
    }

    @IsTest
    static void noCompanyGetsOwnAccountEachTime() {
        RegistrationHandler.registerCandidate(input('Cy', 'Same', 'cy@acct.test', null, 'Account Test Open'));
        RegistrationHandler.registerCandidate(input('Di', 'Same', 'di@acct.test', null, 'Account Test Open'));
        Assert.areEqual(2, [SELECT COUNT() FROM Account WHERE Name = 'Same (Individual)']);
    }

    @IsTest
    static void theBookingIsLinkedToTheAttendeeAndTheirAccount() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('Eve', 'Linked', 'eve@acct.test', 'Linked Co', 'Account Test Open'));
        Opportunity o = [SELECT AccountId, Attendee__r.Email, Account.Name FROM Opportunity WHERE Id = :r.opportunityId];
        Assert.areEqual('eve@acct.test', o.Attendee__r.Email);
        Assert.areEqual('Linked Co', o.Account.Name);
    }
}
