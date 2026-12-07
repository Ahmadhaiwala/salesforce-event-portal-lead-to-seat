// Sending the designed emails for a booking.
@IsTest
private class BookingEmailsTest {

    @TestSetup
    static void setup() {
        Venue__c venue = new Venue__c(Name = 'Mail Hall', Address__c = '1 Main Street', City__c = 'Pune');
        insert venue;
        insert new Product2(Name = 'Mail Event', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 10,
            Status__c = 'Open', Allow_Special_Requests__c = true, Venue__c = venue.Id, Tagline__c = 'Hello');
        Account a = new Account(Name = 'Mail Co');
        insert a;
        List<Contact> people = new List<Contact>{
            new Contact(FirstName = 'Mia', LastName = 'Mailer', Email = 'mia@mail.test', AccountId = a.Id),
            new Contact(FirstName = 'Noemail', LastName = 'Person', AccountId = a.Id)
        };
        insert people;
        List<Opportunity> bookings = new List<Opportunity>();
        for (Integer i = 0; i < 2; i++) {
            bookings.add(new Opportunity(Name = 'Mail booking ' + i, AccountId = a.Id, Attendee__c = people[i].Id,
                StageName = 'Pending Special Approval', CloseDate = Date.today().addDays(10), Seat_Count__c = 2));
        }
        insert bookings;
        Id eventId = [SELECT Id FROM Product2 WHERE Name = 'Mail Event'].Id;
        for (Opportunity o : bookings) {
            o.Event__c = eventId;
        }
        update bookings;
    }

    private static Id bookingId(Integer n) {
        String name = 'Mail booking ' + n;
        return [SELECT Id FROM Opportunity WHERE Name = :name].Id;
    }

    private static BookingEmails.Request request(Id id, String kind) {
        BookingEmails.Request r = new BookingEmails.Request();
        r.bookingId = id;
        r.kind = kind;
        return r;
    }

    @IsTest
    static void everyKindSendsOneMail() {
        for (String kind : new List<String>{ 'BOOKED', 'APPROVED', 'REJECTED', 'REMINDER' }) {
            Integer before = Limits.getEmailInvocations();
            BookingEmails.send(new List<BookingEmails.Request>{ request(bookingId(0), kind) });
            Assert.areEqual(before + 1, Limits.getEmailInvocations(), kind + ' sends one mail');
        }
    }

    @IsTest
    static void anUnknownKindOrNoEmailSendsNothing() {
        Integer before = Limits.getEmailInvocations();
        BookingEmails.send(new List<BookingEmails.Request>{ request(bookingId(0), 'SOMETHING'), request(bookingId(1), 'BOOKED') });
        Assert.areEqual(before, Limits.getEmailInvocations());
    }

    @IsTest
    static void theMailIsBuiltFromTheBooking() {
        Opportunity o = BookingEmails.load(new Set<Id>{ bookingId(0) }).get(bookingId(0));
        EmailTemplates.Data d = BookingEmails.data(o);
        Assert.areEqual('Mia', d.firstName);
        Assert.areEqual('Mail Event', d.eventName);
        Assert.areEqual('Mail Hall', d.venueName);
        Assert.areEqual('1 Main Street, Pune', d.venueAddress);
        Assert.areEqual(2, d.seats);
        Assert.isNotNull(d.registrationRef);

        EmailTemplates.Built b = BookingEmails.build('approved', d);
        Assert.isTrue(b.html.contains('Mail Hall') && b.html.contains(d.registrationRef));
        Assert.isNull(BookingEmails.build('nope', d));
    }

    @IsTest
    static void theDesignedVersionTravelsWithTheRequest() {
        EmailTemplates.Built b = EmailTemplates.rejected(BookingEmails.data(BookingEmails.load(new Set<Id>{ bookingId(0) }).get(bookingId(0))));
        EmailRelay.Request r = BookingEmails.toRequest('mia@mail.test', b);
        Assert.areEqual('mia@mail.test', r.toAddress);
        Assert.areEqual(b.html, r.htmlBody);
        Assert.areEqual(b.text, r.body);
    }
}
