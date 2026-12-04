/**
 * Tests for adding seats when the visitor already holds seats for an event: the plain booking is still refused with
 * the ALREADY answer (now saying how many seats they hold), and when the visitor chooses to add seats the extra seats
 * are booked as one more booking under their name: free events at once, paid events after payment, and full events
 * that take special requests as a new request. Razorpay is mocked.
 */
@IsTest
private class AddSeatsTest {

    private class RzpMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"id":"plink_ADD1","short_url":"https://rzp.io/i/add1","status":"created"}');
            return res;
        }
    }

    private static PaymentService.Config paymentsOn() {
        PaymentService.Config c = new PaymentService.Config();
        c.enabled = true;
        c.keyId = 'rzp_test_key';
        c.keySecret = 'test_secret';
        c.webhookSecret = 'whsec_test';
        c.returnUrl = 'https://site.example.com/';
        return c;
    }

    @TestSetup
    static void setup() {
        Pricebook2 book = new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true);
        insert book;
        List<Product2> events = new List<Product2>{
            new Product2(Name = 'Free Add Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Paid Add Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Tiny Special Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 1, Status__c = 'Open', Allow_Special_Requests__c = true),
            new Product2(Name = 'Tiny Closed Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 1, Status__c = 'Open', Allow_Special_Requests__c = false)
        };
        insert events;
        Id paidId = [SELECT Id FROM Product2 WHERE Name = 'Paid Add Event'].Id;
        insert new PricebookEntry(Pricebook2Id = Test.getStandardPricebookId(), Product2Id = paidId, UnitPrice = 40, IsActive = true);
        insert new PricebookEntry(Pricebook2Id = book.Id, Product2Id = paidId, UnitPrice = 40, IsActive = true);

        // Ada already holds 2 seats of the paid event (made here, not in a test, because a callout cannot follow a save)
        Contact ada = new Contact(FirstName = 'Ada', LastName = 'Adder', Email = 'ada@add.test');
        insert ada;
        insert new Opportunity(Name = 'First', StageName = 'Closed Won', CloseDate = Date.today().addDays(10), Event__c = paidId,
            Attendee__c = ada.Id, Seat_Count__c = 2, Registration_Status__c = 'Confirmed');
    }

    private static RegistrationHandler.CandidateInput form(String eventName, Integer seats, Boolean addSeats) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Ada';
        i.lastName = 'Adder';
        i.email = 'ada@add.test';
        i.eventId = [SELECT Id FROM Product2 WHERE Name = :eventName].Id;
        i.seatCount = seats;
        i.addSeats = addSeats;
        return i;
    }

    private static Decimal seatsLeft(String eventName) {
        return [SELECT Remaining_Seats__c FROM Product2 WHERE Name = :eventName].Remaining_Seats__c;
    }

    @IsTest
    static void aSecondBookingIsRefusedAndSaysHowManySeatsTheyHold() {
        RegistrationHandler.registerCandidate(form('Free Add Event', 2, null));
        RegistrationHandler.RegistrationResult again = RegistrationHandler.registerCandidate(form('Free Add Event', 1, null));
        Assert.areEqual('ALREADY', again.outcome);
        Assert.areEqual(2, again.existingSeats);
        Assert.isNotNull(again.registrationName);
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'ada@add.test' AND Event__r.Name = 'Free Add Event']);
    }

    @IsTest
    static void chosenExtraSeatsOnAFreeEventAreBookedAtOnce() {
        RegistrationHandler.RegistrationResult first = RegistrationHandler.registerCandidate(form('Free Add Event', 2, null));
        Assert.areEqual('BOOKED', first.outcome);
        RegistrationHandler.RegistrationResult more = RegistrationHandler.registerCandidate(form('Free Add Event', 3, true));

        Assert.areEqual('BOOKED', more.outcome);
        Assert.areEqual(3, more.seatCount);
        Assert.areEqual(5, more.totalSeats, '2 before + 3 now');
        Assert.areNotEqual(first.registrationName, more.registrationName, 'the extra seats have their own reference');
        Assert.areEqual(2, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'ada@add.test' AND Event__r.Name = 'Free Add Event' AND Registration_Status__c = 'Confirmed']);
        Assert.areEqual(5, seatsLeft('Free Add Event'), '10 - 2 - 3: the seat flow took the extra seats too');
    }

    @IsTest
    static void addSeatsStillRespectsTheSeatsThatAreLeft() {
        RegistrationHandler.registerCandidate(form('Free Add Event', 5, null));
        RegistrationHandler.registerCandidate(form('Free Add Event', 3, true));   // 2 left
        try {
            RegistrationHandler.registerCandidate(form('Free Add Event', 3, true));
            Assert.fail('only 2 seats are left');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Only 2 seats are left'), e.getMessage());
        }
    }

    @IsTest
    static void addSeatsOnAFullEventThatTakesRequestsBecomesANewRequest() {
        RegistrationHandler.RegistrationResult first = RegistrationHandler.registerCandidate(form('Tiny Special Event', 1, null));
        Assert.areEqual('BOOKED', first.outcome);
        Assert.areEqual(0, seatsLeft('Tiny Special Event'));

        RegistrationHandler.RegistrationResult more = RegistrationHandler.registerCandidate(form('Tiny Special Event', 2, true));
        Assert.areEqual('PENDING', more.outcome);
        Assert.areEqual(2, more.seatCount);
        Assert.areEqual(3, more.totalSeats);
    }

    @IsTest
    static void addSeatsOnAFullEventWithoutRequestsSaysThereAreNoMoreSeats() {
        RegistrationHandler.registerCandidate(form('Tiny Closed Event', 1, null));
        try {
            RegistrationHandler.registerCandidate(form('Tiny Closed Event', 1, true));
            Assert.fail('nothing left to add');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('no more seats'), e.getMessage());
        }
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Attendee__r.Email = 'ada@add.test' AND Event__r.Name = 'Tiny Closed Event']);
    }

    @IsTest
    static void aPaidEventOffersMoreSeatsThenChargesOnlyTheExtraOnes() {
        Id adaId = [SELECT Id FROM Contact WHERE Email = 'ada@add.test'].Id;
        Id paidId = [SELECT Id FROM Product2 WHERE Name = 'Paid Add Event'].Id;
        PaymentService.testConfig = paymentsOn();
        Test.setMock(HttpCalloutMock.class, new RzpMock());

        Test.startTest();
        // without choosing to add: nothing is started
        PaymentService.PaymentStart offer = PaymentService.createPayment(form('Paid Add Event', 1, null));
        Assert.isTrue(offer.alreadyRegistered);
        Assert.areEqual(2, offer.existingSeats);
        Assert.areEqual(0, [SELECT COUNT() FROM Payment__c]);
        // choosing to add 3: the link is for the 3 extra seats only
        PaymentService.PaymentStart start = PaymentService.createPayment(form('Paid Add Event', 3, true));
        Test.stopTest();
        Assert.isNull(start.alreadyRegistered);
        Assert.areEqual(120, start.amount, '3 x 40');
        Assert.isTrue([SELECT Request_JSON__c FROM Payment__c WHERE Id = :start.paymentId].Request_JSON__c.contains('"addSeats":true'));

        // the money arrives: one more booking, and the answer shows all the seats held
        RegistrationHandler.RegistrationResult r = PaymentService.markPaid('plink_ADD1', 'pay_ADD');
        Assert.areEqual('BOOKED', r.outcome);
        Assert.areEqual(3, r.seatCount);
        Assert.areEqual(5, r.totalSeats);
        Assert.areEqual(120, r.totalPrice);
        Assert.areEqual(2, [SELECT COUNT() FROM Opportunity WHERE Attendee__c = :adaId AND Event__c = :paidId]);
        // the visitor coming back after the webhook already booked it gets the same picture
        Assert.areEqual(5, PaymentService.markPaid('plink_ADD1', 'pay_ADD').totalSeats);
    }

    @IsTest
    static void aPaymentForSeatsTheyAlreadyHaveIsStillRefundedWhenNotMarkedAsAddSeats() {
        RegistrationHandler.RegistrationResult r = RegistrationHandler.registerPaid(form('Paid Add Event', 1, null), new Payment__c());
        Assert.areEqual('ALREADY', r.outcome, 'only an explicit add-seats choice makes a second booking');
    }
}
