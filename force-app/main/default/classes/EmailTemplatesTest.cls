// The designed emails: each mail has a subject, an HTML version and a plain text version, shows what it should, and
// escapes what came from a record.
@IsTest
private class EmailTemplatesTest {

    private static EmailTemplates.Data data() {
        EmailTemplates.Data d = new EmailTemplates.Data();
        d.firstName = 'Asha';
        d.fullName = 'Asha Rao';
        d.email = 'asha@example.com';
        d.eventName = 'Salesforce Admin Day';
        d.tagline = 'A day of admin tips';
        d.venueName = 'Grand Hall';
        d.venueAddress = '12 Lake Road, Pune';
        d.startsAt = Datetime.newInstance(2026, 12, 20, 10, 0, 0);
        d.seats = 2;
        d.amount = 1798;
        d.registrationRef = 'REG-0901';
        d.payUrl = 'https://rzp.io/rzp/abc123';
        d.linkExpiresAt = Datetime.newInstance(2026, 12, 10, 18, 0, 0);
        d.paymentId = 'pay_TEST123';
        d.paidOn = Datetime.newInstance(2026, 12, 8, 11, 30, 0);
        return d;
    }

    private static void assertComplete(EmailTemplates.Built b) {
        Assert.isFalse(String.isBlank(b.subject), 'subject');
        Assert.isTrue(b.html.startsWith('<!DOCTYPE html>'), 'html');
        Assert.isTrue(b.html.contains('Hi Asha'), 'greeting');
        Assert.isFalse(String.isBlank(b.text), 'plain text');
        Assert.isTrue(b.text.contains('Asha'), 'plain greeting');
        Assert.isFalse(b.html.contains('null'), 'no null leaks into the page');
    }

    @IsTest
    static void bookedShowsTheTicket() {
        EmailTemplates.Built b = EmailTemplates.booked(data());
        assertComplete(b);
        Assert.isTrue(b.subject.startsWith('You\'re booked!'));
        Assert.isTrue(b.html.contains('REG-0901'), 'registration number');
        Assert.isTrue(b.html.contains('Salesforce Admin Day'));
        Assert.isTrue(b.html.contains('Grand Hall') && b.html.contains('12 Lake Road, Pune'), 'venue');
        Assert.isTrue(b.html.contains('CONFIRMED'));
        Assert.isTrue(b.text.contains('Registration No: REG-0901'));
    }

    @IsTest
    static void aPaidBookingSaysPaid() {
        EmailTemplates.Data d = data();
        d.paid = true;
        Assert.isTrue(EmailTemplates.booked(d).html.contains('>PAID<'));
    }

    @IsTest
    static void approvedShowsTheTicketAsApproved() {
        EmailTemplates.Built b = EmailTemplates.approved(data());
        assertComplete(b);
        Assert.areEqual('Your special request is approved!', b.subject);
        Assert.isTrue(b.html.contains('APPROVED') && b.html.contains('REG-0901'));
    }

    @IsTest
    static void rejectedHasNoTicket() {
        EmailTemplates.Built b = EmailTemplates.rejected(data());
        assertComplete(b);
        Assert.areEqual('About your special request', b.subject);
        Assert.isFalse(b.html.contains('REGISTRATION NO'), 'no ticket for a rejection');
        Assert.isTrue(b.html.contains('the event is full'));
    }

    @IsTest
    static void reminderSaysTomorrow() {
        EmailTemplates.Built b = EmailTemplates.reminder(data());
        assertComplete(b);
        Assert.areEqual('Reminder: Salesforce Admin Day is tomorrow', b.subject);
        Assert.isTrue(b.html.contains('TOMORROW') && b.html.contains('REG-0901'));
    }

    @IsTest
    static void payRequestHasThePayButtonAndTheLink() {
        EmailTemplates.Built b = EmailTemplates.payRequest(data());
        assertComplete(b);
        Assert.isTrue(b.subject.contains('please pay'));
        Assert.isTrue(b.html.contains('href="https://rzp.io/rzp/abc123"'), 'the button links to the payment page');
        Assert.isTrue(b.html.contains('AWAITING PAYMENT'));
        Assert.isTrue(b.html.contains('1,798.00'), 'the amount');
        Assert.isTrue(b.text.contains('https://rzp.io/rzp/abc123') && b.text.contains('Rs 1,798.00'));
    }

    @IsTest
    static void aLinkThatIsNotAWebAddressGetsNoButton() {
        EmailTemplates.Data d = data();
        d.payUrl = 'javascript:alert(1)';
        EmailTemplates.Built b = EmailTemplates.payRequest(d);
        Assert.isFalse(b.html.contains('javascript:'), 'no script link');
        Assert.isFalse(b.html.contains('href='), 'no button at all');
    }

    @IsTest
    static void paymentReceivedHasTheReceiptAndTheTicket() {
        EmailTemplates.Built b = EmailTemplates.paymentReceived(data());
        assertComplete(b);
        Assert.areEqual('Payment received: you are booked!', b.subject);
        Assert.isTrue(b.html.contains('>PAID<') && b.html.contains('REG-0901'));
        Assert.isTrue(b.html.contains('pay_TEST123') && b.html.contains('1,798.00'), 'receipt');
        Assert.isTrue(b.text.contains('Payment ID: pay_TEST123'));
    }

    @IsTest
    static void textFromARecordIsEscaped() {
        EmailTemplates.Data d = data();
        d.eventName = '<script>alert(1)</script> & Co';
        d.firstName = '<b>Hacker</b>';
        EmailTemplates.Built b = EmailTemplates.approved(d);
        Assert.isFalse(b.html.contains('<script>'), 'the event name cannot add a script');
        Assert.isFalse(b.html.contains('<b>Hacker</b>'), 'the first name cannot add markup');
        Assert.isTrue(b.html.contains('&lt;script&gt;'));
    }

    @IsTest
    static void aMissingDetailDoesNotBreakTheMail() {
        EmailTemplates.Data d = new EmailTemplates.Data();
        d.registrationRef = 'REG-0001';
        for (EmailTemplates.Built b : new List<EmailTemplates.Built>{
                EmailTemplates.booked(d), EmailTemplates.approved(d), EmailTemplates.rejected(d),
                EmailTemplates.reminder(d), EmailTemplates.payRequest(d), EmailTemplates.paymentReceived(d) }) {
            Assert.isTrue(b.html.contains('Hi there'), 'no first name: Hi there');
            Assert.isFalse(String.isBlank(b.subject));
        }
    }
}
