@IsTest
private class RegistrationHandlerAccountTest {
    @TestSetup
    static void setup() {
        insert new List<Product2>{
            new Product2(Name = 'Account Test Open', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Account Test Second', IsActive = true, Start_Date__c = Datetime.now().addDays(12), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false)
        };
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

    // ---------- one booking per email per event; a Contact is reused only on an exact match ----------
    private static RegistrationHandler.CandidateInput formFor(String first, String last, String type, String company, String email, String eventName) {
        RegistrationHandler.CandidateInput i = input(first, last, email, company);
        i.accountType = type;
        i.eventId = [SELECT Id FROM Product2 WHERE Name = :eventName].Id;
        return i;
    }

    @IsTest
    static void sameEmailAndEventForAnotherPersonIsAlreadyRegisteredAndMakesNothing() {
        RegistrationHandler.registerCandidate(formFor('Pia', 'One', 'Individual', null, 'pia@pair.test', 'Account Test Open'));
        Integer contacts = [SELECT COUNT() FROM Contact];
        Integer leads = [SELECT COUNT() FROM Lead];
        RegistrationHandler.RegistrationResult b = RegistrationHandler.registerCandidate(formFor('Pat', 'Two', 'Individual', null, 'pia@pair.test', 'Account Test Open'));
        Assert.areEqual('ALREADY', b.outcome);
        Assert.areEqual(contacts, [SELECT COUNT() FROM Contact], 'a refused booking makes no Contact');
        Assert.areEqual(leads, [SELECT COUNT() FROM Lead], 'a refused booking makes no Lead');
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'pia@pair.test']);
    }

    @IsTest
    static void aSecondPersonOnTheSameEmailCanAddSeatsToTheFirstBooking() {
        RegistrationHandler.RegistrationResult a = RegistrationHandler.registerCandidate(formFor('Pia', 'One', 'Individual', null, 'pia@add.test', 'Account Test Open'));
        RegistrationHandler.CandidateInput more = formFor('Pat', 'Two', 'Individual', null, 'pia@add.test', 'Account Test Open');
        more.addSeats = true;
        more.seatCount = 2;
        RegistrationHandler.RegistrationResult b = RegistrationHandler.registerCandidate(more);
        Assert.areEqual('BOOKED', b.outcome);
        Assert.areEqual(3, b.totalSeats, '1 + 2 seats');
        Assert.areEqual(a.contactId, b.contactId, 'the extra seats go on the first booking attendee');
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'pia@add.test']);
        Assert.areEqual(2, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'pia@add.test']);
    }

    @IsTest
    static void sameEmailInAnotherEventWithAnotherNameIsAnotherContact() {
        RegistrationHandler.RegistrationResult a = RegistrationHandler.registerCandidate(formFor('Pia', 'One', 'Individual', null, 'pia@two.test', 'Account Test Open'));
        RegistrationHandler.RegistrationResult b = RegistrationHandler.registerCandidate(formFor('Pat', 'Two', 'Individual', null, 'pia@two.test', 'Account Test Second'));
        Assert.areEqual('BOOKED', b.outcome, 'the email is free in a different event');
        Assert.areNotEqual(a.contactId, b.contactId);
        Assert.areEqual(2, [SELECT COUNT() FROM Contact WHERE Email = 'pia@two.test']);
    }

    @IsTest
    static void sameEverythingInAnotherEventReusesTheContact() {
        RegistrationHandler.RegistrationResult a = RegistrationHandler.registerCandidate(formFor('Pia', 'Same', 'Company', 'Same Pair Co', 'pia@same.test', 'Account Test Open'));
        RegistrationHandler.RegistrationResult b = RegistrationHandler.registerCandidate(formFor('Pia', 'Same', 'Company', 'Same Pair Co', 'pia@same.test', 'Account Test Second'));
        Assert.areEqual(a.contactId, b.contactId);
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'pia@same.test']);
    }

    @IsTest
    static void sameIndividualInAnotherEventReusesTheContactAndTheirOwnAccount() {
        RegistrationHandler.RegistrationResult a = RegistrationHandler.registerCandidate(formFor('Pia', 'Solo', 'Individual', null, 'pia@solo.test', 'Account Test Open'));
        RegistrationHandler.RegistrationResult b = RegistrationHandler.registerCandidate(formFor('Pia', 'Solo', 'Individual', null, 'pia@solo.test', 'Account Test Second'));
        Assert.areEqual(a.contactId, b.contactId);
        Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE Name = 'Pia Solo (Individual)']);
    }

    @IsTest
    static void aDifferentCompanyMakesANewContact() {
        RegistrationHandler.RegistrationResult a = RegistrationHandler.registerCandidate(formFor('Pia', 'Same', 'Company', 'Alpha Pair Co', 'pia@co.test', 'Account Test Open'));
        RegistrationHandler.RegistrationResult b = RegistrationHandler.registerCandidate(formFor('Pia', 'Same', 'Company', 'Beta Pair Co', 'pia@co.test', 'Account Test Second'));
        Assert.areNotEqual(a.contactId, b.contactId);
        Assert.areEqual(2, [SELECT COUNT() FROM Contact WHERE Email = 'pia@co.test']);
    }

    @IsTest
    static void aDifferentLastNameMakesANewContact() {
        RegistrationHandler.RegistrationResult a = RegistrationHandler.registerCandidate(formFor('Pia', 'Smith', 'Individual', null, 'pia@name.test', 'Account Test Open'));
        RegistrationHandler.RegistrationResult b = RegistrationHandler.registerCandidate(formFor('Pia', 'Smyth', 'Individual', null, 'pia@name.test', 'Account Test Second'));
        Assert.areNotEqual(a.contactId, b.contactId);
    }

    @IsTest
    static void anExistingContactIsNeverOverwritten() {
        Account acct = new Account(Name = 'Keep Co');
        insert acct;
        Contact keep = new Contact(FirstName = 'Kay', LastName = 'Keeper', Email = 'kay@keep.test', AccountId = acct.Id, Phone = '111', Title = 'Old Title');
        insert keep;
        RegistrationHandler.CandidateInput i = formFor('Kay', 'Keeper', 'Company', 'Keep Co', 'kay@keep.test', 'Account Test Open');
        i.phone = '999';
        i.jobTitle = 'New Title';
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(i);
        Assert.areEqual(keep.Id, r.contactId, 'an exact match is reused');
        Contact after = [SELECT Phone, Title FROM Contact WHERE Id = :keep.Id];
        Assert.areEqual('111', after.Phone);
        Assert.areEqual('Old Title', after.Title);
    }

    @IsTest
    static void anExistingLeadIsNeitherMatchedNorChanged() {
        Lead mine = new Lead(FirstName = 'Lea', LastName = 'Dee', Email = 'lea@lead.test', Company = 'Lead Co', Description = 'follow up by hand');
        insert mine;
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(formFor('Lea', 'Dee', 'Company', 'Lead Co', 'lea@lead.test', 'Account Test Open'));
        Assert.areEqual('BOOKED', r.outcome);
        Lead after = [SELECT IsConverted, Description, Status FROM Lead WHERE Id = :mine.Id];
        Assert.isFalse(after.IsConverted, 'the existing Lead is not used');
        Assert.areEqual('follow up by hand', after.Description);
        Assert.areEqual(2, [SELECT COUNT() FROM Lead WHERE Email = 'lea@lead.test'], 'the booking made its own Lead');
    }
}
