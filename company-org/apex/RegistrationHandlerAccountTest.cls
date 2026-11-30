@IsTest
private class RegistrationHandlerAccountTest {
    @TestSetup
    static void setup() {
        insert new Event__c(Name = 'Account Test Open', Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false);
    }

    private static RegistrationHandler.CandidateInput input(String first, String last, String email, String company) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = first;
        i.lastName = last;
        i.email = email;
        i.company = company;
        i.eventId = [SELECT Id FROM Event__c WHERE Name = 'Account Test Open'].Id;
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
        Assert.areEqual(2, [SELECT COUNT() FROM Account WHERE Name = 'Same (Individual)']);
    }
}
