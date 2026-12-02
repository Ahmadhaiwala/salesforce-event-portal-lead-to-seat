// Every event has its own Lead, Contact and Account. Nothing is matched across events;
// the only duplicate check is the same email on the same event.
@IsTest
private class RegistrationHandlerPerEventTest {
    @TestSetup
    static void setup() {
        insert new List<Product2>{
            new Product2(Name = 'Per Event A', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Per Event B', IsActive = true, Start_Date__c = Datetime.now().addDays(11), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false)
        };
    }

    private static RegistrationHandler.CandidateInput input(String email, String eventName) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Pia';
        i.lastName = 'Perevent';
        i.email = email;
        i.company = 'Per Event Co';
        i.eventId = [SELECT Id FROM Product2 WHERE Name = :eventName].Id;
        return i;
    }

    @IsTest
    static void sameEmailOnTwoEventsMakesTwoContactsAndTwoAccounts() {
        RegistrationHandler.RegistrationResult a = RegistrationHandler.registerCandidate(input('pia@per.test', 'Per Event A'));
        RegistrationHandler.RegistrationResult b = RegistrationHandler.registerCandidate(input('pia@per.test', 'Per Event B'));
        Assert.areEqual('BOOKED', a.outcome);
        Assert.areEqual('BOOKED', b.outcome);
        Assert.areNotEqual(a.contactId, b.contactId, 'each event has its own Contact');
        Assert.areEqual(2, [SELECT COUNT() FROM Contact WHERE Email = 'pia@per.test']);
        Assert.areEqual(2, [SELECT COUNT() FROM Account WHERE Name = 'Per Event Co']);
        Assert.areEqual(2, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'pia@per.test' AND Registration_Status__c = 'Confirmed']);
    }

    @IsTest
    static void sameEmailOnTheSameEventIsRefused() {
        RegistrationHandler.registerCandidate(input('same@per.test', 'Per Event A'));
        RegistrationHandler.RegistrationResult second = RegistrationHandler.registerCandidate(input('SAME@per.test ', 'Per Event A'));
        Assert.areEqual('ALREADY', second.outcome, 'the email check ignores case and spaces');
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'same@per.test']);
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'same@per.test']);
    }

    @IsTest
    static void aContactThatAlreadyExistsDoesNotStopANewOneForTheEvent() {
        insert new Contact(FirstName = 'Pia', LastName = 'Perevent', Email = 'old@per.test');
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('old@per.test', 'Per Event A'));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(2, [SELECT COUNT() FROM Contact WHERE Email = 'old@per.test'], 'the old Contact is left alone and a new one is made');
    }
}
