/**
 * Tests for the Opportunity and Product2 automation that RegistrationHandler relies on:
 *   Product2_Init_Seats         new event starts with all seats free
 *   sit_engine_on_opportunity   a Confirmed booking takes its seats off the event
 *   Opportunity_VIP_Outcome     an approved booking takes its seats off (never below 0)
 *   Block_When_Full / Seat_Count_One_To_Five validation rules on Opportunity
 * The flows run automatically during these tests. Events here have no Event Owner, so a Pending
 * Approval booking is not sent to the approval process; the tests change its status directly.
 */
@IsTest
private class RegistrationHandlerTest {

    private static Product2 makeEvent(Integer maxSeats, Boolean allowSpecial) {
        Product2 ev = new Product2(
            Name                      = 'Handler Test Event',
            IsActive                  = true,
            Start_Date__c             = System.now().addDays(10),
            Max_Seats__c              = maxSeats,
            Allow_Special_Requests__c = allowSpecial,
            Status__c                 = 'Open'
        );
        insert ev;
        return ev;
    }

    private static Contact makeAttendee() {
        Contact c = new Contact(FirstName = 'Han', LastName = 'Dler', Email = 'han.dler@handler.test');
        insert c;
        return c;
    }

    private static Opportunity makeBooking(Id eventId, Id attendeeId, Integer seats, String status) {
        return new Opportunity(
            Name                   = 'Test booking',
            StageName              = status == 'Confirmed' ? 'Closed Won' : 'Prospecting',
            CloseDate              = Date.today().addDays(30),
            Event__c               = eventId,
            Attendee__c            = attendeeId,
            Seat_Count__c          = seats,
            Registration_Status__c = status
        );
    }

    private static Decimal seatsLeft(Id eventId) {
        return [SELECT Remaining_Seats__c FROM Product2 WHERE Id = :eventId].Remaining_Seats__c;
    }

    @IsTest
    static void newEventStartsWithAllSeatsFree() {
        Product2 ev = makeEvent(50, false);
        Assert.areEqual(50, seatsLeft(ev.Id));
    }

    @IsTest
    static void confirmedBookingTakesItsSeatsOffTheEvent() {
        Product2 ev = makeEvent(5, false);
        Contact c = makeAttendee();

        Test.startTest();
        insert makeBooking(ev.Id, c.Id, 2, 'Confirmed');
        Test.stopTest();

        Assert.areEqual(3, seatsLeft(ev.Id));
    }

    @IsTest
    static void interestListOpportunityNeverTakesASeat() {
        Product2 ev = makeEvent(5, false);
        Contact c = makeAttendee();
        Opportunity interest = makeBooking(ev.Id, c.Id, null, 'Interest List');
        interest.StageName = 'Closed Lost';
        insert interest;
        Assert.areEqual(5, seatsLeft(ev.Id), 'an Interest List opportunity has no seat count and takes nothing');
    }

    @IsTest
    static void pendingBookingDoesNotTakeSeats() {
        Product2 ev = makeEvent(5, true);
        Contact c = makeAttendee();

        Test.startTest();
        insert makeBooking(ev.Id, c.Id, 2, 'Pending Approval');
        Test.stopTest();

        Assert.areEqual(5, seatsLeft(ev.Id));
    }

    @IsTest
    static void validationRuleBlocksFullEvent() {
        Product2 ev = makeEvent(1, false);
        ev.Remaining_Seats__c = 0;
        update ev;
        Contact c = makeAttendee();

        try {
            insert makeBooking(ev.Id, c.Id, 1, 'Confirmed');
            Assert.fail('Block_When_Full should have stopped this insert');
        } catch (DmlException e) {
            Assert.isTrue(e.getMessage().contains('this event is full'), e.getMessage());
        }
    }

    @IsTest
    static void fullEventThatTakesSpecialRequestsAcceptsAPendingBooking() {
        Product2 ev = makeEvent(1, true);
        ev.Remaining_Seats__c = 0;
        update ev;
        Contact c = makeAttendee();
        insert makeBooking(ev.Id, c.Id, 1, 'Pending Approval');
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Event__c = :ev.Id AND Registration_Status__c = 'Pending Approval']);
    }

    @IsTest
    static void fullEventAcceptsAnInterestListOpportunity() {
        Product2 ev = makeEvent(1, false);
        ev.Remaining_Seats__c = 0;
        update ev;
        Contact c = makeAttendee();
        Opportunity interest = makeBooking(ev.Id, c.Id, null, 'Interest List');
        interest.StageName = 'Closed Lost';
        insert interest;
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Event__c = :ev.Id AND Registration_Status__c = 'Interest List']);
    }

    @IsTest
    static void seatCountMustBeBetweenOneAndFive() {
        Product2 ev = makeEvent(20, false);
        Contact c = makeAttendee();
        for (Integer bad : new List<Integer>{ 0, 6 }) {
            try {
                insert makeBooking(ev.Id, c.Id, bad, 'Confirmed');
                Assert.fail(bad + ' seats should be refused');
            } catch (DmlException e) {
                Assert.isTrue(e.getMessage().contains('between 1 and 5'), e.getMessage());
            }
        }
    }

    @IsTest
    static void approvalTakesTheSeats() {
        Product2 ev = makeEvent(5, true);
        Contact c = makeAttendee();
        Opportunity booking = makeBooking(ev.Id, c.Id, 2, 'Pending Approval');
        insert booking;

        Test.startTest();
        booking.Registration_Status__c = 'Approved';
        update booking;
        Test.stopTest();

        Assert.areEqual(3, seatsLeft(ev.Id));
    }

    @IsTest
    static void approvalNeverMakesSeatsNegative() {
        Product2 ev = makeEvent(1, true);
        ev.Remaining_Seats__c = 0;
        update ev;
        Contact c = makeAttendee();
        Opportunity booking = makeBooking(ev.Id, c.Id, 3, 'Pending Approval');
        insert booking;

        Test.startTest();
        booking.Registration_Status__c = 'Approved';
        update booking;
        Test.stopTest();

        Assert.areEqual(0, seatsLeft(ev.Id));
    }

    @IsTest
    static void rejectionDoesNotTouchSeats() {
        Product2 ev = makeEvent(5, true);
        Contact c = makeAttendee();
        Opportunity booking = makeBooking(ev.Id, c.Id, 2, 'Pending Approval');
        insert booking;

        Test.startTest();
        booking.Registration_Status__c = 'Rejected';
        update booking;
        Test.stopTest();

        Assert.areEqual(5, seatsLeft(ev.Id));
    }
}
