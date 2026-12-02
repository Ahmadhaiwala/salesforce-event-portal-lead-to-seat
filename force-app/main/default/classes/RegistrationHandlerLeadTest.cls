// Lead handling around bookings. Events have no Event Owner here, so a Pending Approval booking
// is not sent to the approval process; the tests change its status directly, which starts the
// Opportunity_VIP_Outcome flow exactly as the approval process would.
@IsTest
private class RegistrationHandlerLeadTest {
    @TestSetup
    static void setup() {
        insert new List<Product2>{
            new Product2(Name = 'Lead Test Open', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Lead Test VIP',  IsActive = true, Start_Date__c = Datetime.now().addDays(11), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = true),
            new Product2(Name = 'Lead Test Full', IsActive = true, Start_Date__c = Datetime.now().addDays(12), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false)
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
        i.firstName = 'Lena';
        i.lastName = 'Leadtest';
        i.email = email;
        i.eventId = evId;
        return i;
    }

    private static Integer openLeads(String email) {
        return [SELECT COUNT() FROM Lead WHERE Email = :email AND IsConverted = false AND Status != 'Closed - Not Converted'];
    }

    private static Opportunity pendingBooking(String email) {
        return [SELECT Id FROM Opportunity WHERE Attendee__r.Email = :email AND Registration_Status__c = 'Pending Approval' LIMIT 1];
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
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity WHERE Registration_Status__c IN ('Confirmed', 'Pending Approval')], 'no booking for a turned-away person');
    }

    @IsTest
    static void aSecondRequestOnTheSameEventDoesNotDuplicateTheOpenLead() {
        makeFull('Lead Test Full');
        RegistrationHandler.registerCandidate(input('twice@lead.test', eventId('Lead Test Full')));
        RegistrationHandler.registerCandidate(input('twice@lead.test', eventId('Lead Test Full')));
        Assert.areEqual(1, openLeads('twice@lead.test'));
    }

    @IsTest
    static void eachEventKeepsItsOwnOpenLead() {
        makeFull('Lead Test VIP');
        makeFull('Lead Test Full');
        RegistrationHandler.registerCandidate(input('two@lead.test', eventId('Lead Test VIP')));
        RegistrationHandler.registerCandidate(input('two@lead.test', eventId('Lead Test Full')));
        Assert.areEqual(2, openLeads('two@lead.test'), 'one open Lead per event');
    }

    @IsTest
    static void gettingASeatOnAnotherEventLeavesTheLeadOpen() {
        makeFull('Lead Test Full');
        RegistrationHandler.registerCandidate(input('later@lead.test', eventId('Lead Test Full')));
        Assert.areEqual(1, openLeads('later@lead.test'));
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('later@lead.test', eventId('Lead Test Open')));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(1, openLeads('later@lead.test'), 'the lead is about a different event, so it stays open');
    }

    @IsTest
    static void gettingASeatOnTheSameEventUsesTheOpenLead() {
        makeFull('Lead Test Full');
        RegistrationHandler.registerCandidate(input('same@lead.test', eventId('Lead Test Full')));
        Assert.areEqual(1, openLeads('same@lead.test'));
        Product2 e = [SELECT Id FROM Product2 WHERE Name = 'Lead Test Full'];
        e.Remaining_Seats__c = 5;
        update e;
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerCandidate(input('same@lead.test', e.Id));
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(0, openLeads('same@lead.test'), 'the event\'s own lead is used up once they have a seat');
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'same@lead.test'], 'the open lead was converted, not duplicated');
    }

    @IsTest
    static void approvalOnlyClosesTheLeadForThatEvent() {
        makeFull('Lead Test VIP');
        makeFull('Lead Test Full');
        RegistrationHandler.registerCandidate(input('other@lead.test', eventId('Lead Test Full')));
        RegistrationHandler.registerCandidate(input('other@lead.test', eventId('Lead Test VIP')));
        Assert.areEqual(2, openLeads('other@lead.test'));
        Opportunity booking = pendingBooking('other@lead.test');
        Test.startTest();
        booking.Registration_Status__c = 'Approved';
        update booking;
        Test.stopTest();
        Assert.areEqual(1, openLeads('other@lead.test'), 'the other event\'s lead stays open');
        Assert.isTrue([SELECT Description FROM Lead WHERE Email = 'other@lead.test' AND IsConverted = false AND Status != 'Closed - Not Converted'].Description.contains('Lead Test Full'));
    }

    @IsTest
    static void approvalClosesTheOpenLead() {
        makeFull('Lead Test VIP');
        RegistrationHandler.registerCandidate(input('approve@lead.test', eventId('Lead Test VIP')));
        Assert.areEqual(1, openLeads('approve@lead.test'));
        Opportunity booking = pendingBooking('approve@lead.test');
        Test.startTest();
        booking.Registration_Status__c = 'Approved';
        update booking;
        Test.stopTest();
        Assert.areEqual(0, openLeads('approve@lead.test'), 'approving should close the lead');
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'approve@lead.test' AND Status = 'Closed - Not Converted']);
    }

    @IsTest
    static void rejectionKeepsTheOpenLead() {
        makeFull('Lead Test VIP');
        RegistrationHandler.registerCandidate(input('reject@lead.test', eventId('Lead Test VIP')));
        Opportunity booking = pendingBooking('reject@lead.test');
        Test.startTest();
        booking.Registration_Status__c = 'Rejected';
        update booking;
        Test.stopTest();
        Assert.areEqual(1, openLeads('reject@lead.test'), 'a rejected person stays an open lead');
    }
}
