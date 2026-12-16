/**
 * Backs the "Booking and payment" panel on the Case page, so an agent can deal with "my ticket email never arrived"
 * and "give me my money back" without leaving the case:
 *
 *   getSummary     the booking this case is about: event, seats, status, the email on file, and its payments
 *   linkBooking    the visitor typed a reference the portal could not match: the agent finds the booking and links it
 *   resendTicket   builds the same designed email the booking flow sends and sends it again, to the address on file
 *                  or to a corrected one, and logs it on the case
 *   refund         gives the money for one payment back through Razorpay (the whole payment), saves the result on the
 *                  payment and the booking, optionally cancels the booking and returns its seats, and notes it on the
 *                  case. Only people with the "Support - Process refunds" custom permission can do this.
 *
 * "without sharing" because agent profiles cannot read Payment__c; the case itself is always loaded with sharing first,
 * so an agent only ever sees the booking of a case they can open. Never trusts an id from the page: the booking and the
 * payment must belong to the case.
 */
public without sharing class SupportBookingController {

    public static final String REFUND_PERMISSION = 'Support_Process_Refunds';
    private static final Set<String> REFUNDABLE = new Set<String>{ 'Paid', 'Booked', 'Needs Refund' };
    // a payment link is good for 72 hours (see ApprovalPayment)
    private static final Integer LINK_HOURS = 72;

    // Tests cannot hand the running user a custom permission, so they set this.
    @TestVisible private static Boolean testMayRefund;

    public class PaymentRow {
        @AuraEnabled public Id id;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Integer seats;
        @AuraEnabled public String status;
        @AuraEnabled public String razorpayPaymentId;
        @AuraEnabled public String refundId;
        @AuraEnabled public Datetime paidOn;
        @AuraEnabled public Boolean canRefund;
    }

    public class Summary {
        @AuraEnabled public Boolean hasBooking = false;
        @AuraEnabled public Id bookingId;
        @AuraEnabled public String typedRef;           // what the visitor typed, when it matched nothing
        @AuraEnabled public String registrationRef;
        @AuraEnabled public String attendeeName;
        @AuraEnabled public String attendeeEmail;
        @AuraEnabled public String caseEmail;
        @AuraEnabled public String eventName;
        @AuraEnabled public Datetime eventStart;
        @AuraEnabled public Integer seats;
        @AuraEnabled public Integer guestCount;
        @AuraEnabled public String bookingStatus;
        @AuraEnabled public String paymentStatus;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public List<PaymentRow> payments = new List<PaymentRow>();
        // the email that "Resend" would send, or why none can be sent
        @AuraEnabled public String resendLabel;
        @AuraEnabled public String resendNote;
        @AuraEnabled public Boolean resendToGuests = false;
        @AuraEnabled public Boolean mayRefund = false;
        // refunding can also cancel the booking, but only when this one payment is all the booking holds
        @AuraEnabled public Boolean canCancelBooking = false;
    }

    // The case is read with sharing: an agent who cannot open the case gets nothing.
    private with sharing class CaseAccess {
        Case load(Id caseId) {
            List<Case> rows = [
                SELECT Id, CaseNumber, Booking__c, Registration_Ref__c, SuppliedEmail, Contact.Email
                FROM Case WHERE Id = :caseId LIMIT 1
            ];
            if (rows.isEmpty()) {
                throw fail('Case not found.');
            }
            return rows[0];
        }
    }

    // ---------- the panel ----------
    @AuraEnabled
    public static Summary getSummary(Id caseId) {
        Case c = new CaseAccess().load(caseId);
        Summary s = new Summary();
        s.mayRefund = mayRefund();
        s.caseEmail = c.Contact != null && String.isNotBlank(c.Contact.Email) ? c.Contact.Email : c.SuppliedEmail;
        if (c.Booking__c == null) {
            s.typedRef = c.Registration_Ref__c;
            return s;
        }
        Opportunity o = loadBooking(c.Booking__c);
        if (o == null) {
            s.typedRef = c.Registration_Ref__c;
            return s;
        }
        s.hasBooking = true;
        s.bookingId = o.Id;
        s.registrationRef = o.Registration_Ref__c;
        s.attendeeName = o.Attendee__r.Name;
        s.attendeeEmail = o.Attendee__r.Email;
        s.eventName = o.Event__r.Name;
        s.eventStart = o.Event__r.Start_Date__c;
        s.seats = o.Seat_Count__c == null ? 1 : Integer.valueOf(o.Seat_Count__c);
        s.bookingStatus = o.Registration_Status__c;
        s.paymentStatus = o.Payment_Status__c;
        s.amount = o.Amount;
        s.guestCount = [SELECT COUNT() FROM Booking_Guest__c WHERE Opportunity__c = :o.Id];

        List<Payment__c> payments = paymentsOf(o.Id);
        Integer withMoney = 0;
        for (Payment__c p : payments) {
            if (String.isNotBlank(p.Razorpay_Payment_Id__c)) {
                withMoney++;
            }
        }
        for (Payment__c p : payments) {
            if (String.isBlank(p.Razorpay_Payment_Id__c)) {
                continue;   // a link nobody paid: nothing to show or refund
            }
            PaymentRow r = new PaymentRow();
            r.id = p.Id;
            r.amount = p.Amount__c;
            r.seats = p.Seat_Count__c == null ? null : Integer.valueOf(p.Seat_Count__c);
            r.status = p.Status__c;
            r.razorpayPaymentId = p.Razorpay_Payment_Id__c;
            r.refundId = p.Refund_Id__c;
            r.paidOn = p.Paid_On__c;
            r.canRefund = isRefundable(p);
            s.payments.add(r);
        }
        s.canCancelBooking = withMoney == 1 && isLive(o);

        Plan plan = planResend(o, payments);
        s.resendLabel = plan.label;
        s.resendNote = plan.note;
        s.resendToGuests = plan.guestKind != null && s.guestCount > 0;
        return s;
    }

    @AuraEnabled
    public static String linkBooking(Id caseId, String reference) {
        Case c = new CaseAccess().load(caseId);
        String ref = String.isBlank(reference) ? null : reference.trim();
        if (ref == null) {
            throw fail('Enter the registration reference.');
        }
        List<Opportunity> found = [SELECT Id, Registration_Ref__c FROM Opportunity WHERE Registration_Ref__c = :ref LIMIT 1];
        if (found.isEmpty()) {
            throw fail('No booking has the reference "' + ref + '".');
        }
        update new Case(Id = c.Id, Booking__c = found[0].Id, Registration_Ref__c = found[0].Registration_Ref__c);
        note(c.Id, 'Booking ' + found[0].Registration_Ref__c + ' linked to this case by ' + UserInfo.getName() + '.');
        return 'Linked to booking ' + found[0].Registration_Ref__c + '.';
    }

    // ---------- resend the ticket email ----------
    @AuraEnabled
    public static String resendTicket(Id caseId, String toAddress, Boolean alsoGuests) {
        Case c = new CaseAccess().load(caseId);
        String to = String.isBlank(toAddress) ? null : toAddress.trim();
        if (to == null || !Pattern.matches('[^@\\s,;]+@[^@\\s,;]+\\.[^@\\s,;]+', to)) {
            throw fail('Enter one valid email address.');
        }
        if (c.Booking__c == null) {
            throw fail('This case has no booking to send a ticket for.');
        }
        Opportunity o = loadBooking(c.Booking__c);
        if (o == null) {
            throw fail('The booking was not found.');
        }
        List<Payment__c> payments = paymentsOf(o.Id);
        Plan plan = planResend(o, payments);
        if (plan.kind == null) {
            throw fail(plan.note);
        }

        EmailTemplates.Data d = BookingEmails.data(o);
        EmailTemplates.Built built;
        if (plan.kind == 'BOOKED') {
            built = BookingEmails.build('BOOKED', d);
        } else if (plan.kind == 'PAID') {
            d.paid = true;
            d.paymentId = plan.payment == null ? null : plan.payment.Razorpay_Payment_Id__c;
            d.paidOn = plan.payment == null ? null : plan.payment.Paid_On__c;
            built = EmailTemplates.paymentReceived(d);
        } else {
            d.payUrl = plan.payment.Pay_Url__c;
            built = EmailTemplates.payRequest(d);
        }
        try {
            BookingEmails.deliver(to, built);
            if (alsoGuests == true && plan.guestKind != null) {
                BookingEmails.sendToGuests(new Set<Id>{ o.Id }, plan.guestKind);
            }
        } catch (Exception e) {
            throw fail('The email was not sent: ' + e.getMessage());
        }
        insert new EmailMessage(
            ParentId = c.Id,
            RelatedToId = c.Id,
            Subject = built.subject,
            TextBody = built.text,
            ToAddress = to,
            FromAddress = Label.Support_Reply_Sender_Address,
            FromName = 'Event Team',
            Incoming = false,
            Status = '3',
            MessageDate = System.now()
        );
        return plan.label + ' sent to ' + to + (alsoGuests == true && plan.guestKind != null ? ' and to the guests' : '') + '.';
    }

    // ---------- refund ----------
    @AuraEnabled
    public static String refund(Id caseId, Id paymentId, String reason, Boolean cancelBooking) {
        if (!mayRefund()) {
            throw fail('Only Payments support can refund. Ask a Payments agent or a Support manager.');
        }
        String why = String.isBlank(reason) ? '' : reason.trim();
        if (why.length() < 5) {
            throw fail('Say why the money is being refunded (a few words).');
        }
        Case c = new CaseAccess().load(caseId);
        if (c.Booking__c == null) {
            throw fail('This case has no booking.');
        }
        // the payment must belong to this case's booking; locked so two agents cannot refund it together
        List<Payment__c> rows = [
            SELECT Id, Status__c, Amount__c, Seat_Count__c, Razorpay_Payment_Id__c, Refund_Id__c, Failure_Reason__c, Opportunity__c
            FROM Payment__c WHERE Id = :paymentId AND Opportunity__c = :c.Booking__c FOR UPDATE
        ];
        if (rows.isEmpty()) {
            throw fail('That payment does not belong to this case\'s booking.');
        }
        Payment__c p = rows[0];
        if (!isRefundable(p)) {
            throw fail(p.Status__c == 'Refunded' || String.isNotBlank(p.Refund_Id__c)
                ? 'This payment was already refunded.'
                : 'This payment cannot be refunded (status: ' + p.Status__c + ').');
        }
        Opportunity o = loadBooking(c.Booking__c);
        Integer withMoney = 0;
        for (Payment__c other : paymentsOf(c.Booking__c)) {
            if (String.isNotBlank(other.Razorpay_Payment_Id__c)) {
                withMoney++;
            }
        }
        Boolean cancel = cancelBooking == true && o != null && withMoney == 1 && isLive(o);

        // Razorpay first, before anything is saved (a callout cannot follow a save). Nothing is changed if it says no.
        String refundId;
        try {
            refundId = RazorpayClient.refund(p.Razorpay_Payment_Id__c, RazorpayClient.toPaise(p.Amount__c));
        } catch (Exception e) {
            throw fail('Razorpay did not refund: ' + e.getMessage());
        }

        // The money is gone now. If saving fails, say so loudly: someone must record it by hand.
        try {
            p.Refund_Id__c = refundId;
            p.Status__c = 'Refunded';
            update p;
            if (o != null) {
                if (cancel) {
                    update new Opportunity(Id = o.Id, StageName = 'Closed Lost', Registration_Status__c = 'Abandoned',
                        Loss_Reason__c = 'Abandoned', Payment_Status__c = 'Refunded');
                    giveSeatsBack(o.Event__c, o.Seat_Count__c == null ? 1 : o.Seat_Count__c);
                } else {
                    update new Opportunity(Id = o.Id, Payment_Status__c = 'Refunded');
                }
            }
        } catch (Exception e) {
            throw fail('The refund went through at Razorpay (refund id ' + refundId
                + ') but saving it failed: ' + e.getMessage() + ' Record it on the payment by hand.');
        }
        note(c.Id, 'Refund of ' + p.Amount__c + ' INR issued by ' + UserInfo.getName()
            + '. Razorpay refund id: ' + refundId + '. Reason: ' + why
            + (cancel ? ' The booking was cancelled and its seats returned to the event.' : ''));
        return 'Refunded ' + p.Amount__c + ' (refund id ' + refundId + ').'
            + (cancel ? ' The booking is cancelled and its seats are back on sale.' : '')
            + ' Use the Refund update template to tell the customer.';
    }

    // ---------- helpers ----------
    public static Boolean mayRefund() {
        if (testMayRefund != null) {
            return testMayRefund;
        }
        return FeatureManagement.checkPermission(REFUND_PERMISSION);
    }

    @TestVisible
    private static Boolean isRefundable(Payment__c p) {
        return REFUNDABLE.contains(p.Status__c) && String.isNotBlank(p.Razorpay_Payment_Id__c)
            && String.isBlank(p.Refund_Id__c) && p.Amount__c != null && p.Amount__c > 0;
    }

    private static Boolean isLive(Opportunity o) {
        return o.Registration_Status__c == 'Confirmed' || o.Registration_Status__c == 'Approved';
    }

    private static Opportunity loadBooking(Id bookingId) {
        List<Opportunity> rows = [
            SELECT Id, Amount, Seat_Count__c, Registration_Ref__c, Registration_Status__c, Payment_Status__c, Event__c,
                   Attendee__r.Email, Attendee__r.FirstName, Attendee__r.Name,
                   Event__r.Name, Event__r.Start_Date__c, Event__r.Tagline__c,
                   Event__r.Venue__r.Name, Event__r.Venue__r.Address__c, Event__r.Venue__r.City__c
            FROM Opportunity WHERE Id = :bookingId LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0];
    }

    private static List<Payment__c> paymentsOf(Id bookingId) {
        return [
            SELECT Id, Status__c, Amount__c, Seat_Count__c, Razorpay_Payment_Id__c, Refund_Id__c, Paid_On__c, Pay_Url__c, CreatedDate
            FROM Payment__c WHERE Opportunity__c = :bookingId ORDER BY CreatedDate DESC
        ];
    }

    // What "Resend" would send for this booking.
    private class Plan {
        String kind;        // BOOKED, PAID or PAYLINK; null when nothing can be sent
        String label;
        String note;
        String guestKind;   // the mail the guests get, when they get one
        Payment__c payment;
    }

    private static Plan planResend(Opportunity o, List<Payment__c> payments) {
        Plan plan = new Plan();
        String status = o.Registration_Status__c;
        String pay = o.Payment_Status__c;
        Payment__c paid;
        Payment__c openLink;
        for (Payment__c p : payments) {
            if (paid == null && String.isNotBlank(p.Razorpay_Payment_Id__c) && p.Status__c != 'Refunded') {
                paid = p;
            }
            if (openLink == null && p.Status__c == 'Created' && String.isNotBlank(p.Pay_Url__c)
                    && p.CreatedDate > Datetime.now().addHours(-LINK_HOURS)) {
                openLink = p;
            }
        }
        if (pay == 'Refunded') {
            plan.note = 'This booking was refunded, so no ticket is sent.';
        } else if (status == 'Confirmed') {
            plan.kind = 'BOOKED';
            plan.label = 'Booking confirmation and ticket';
            plan.guestKind = 'BOOKED';
        } else if (status == 'Approved' && pay == 'Paid') {
            plan.kind = 'PAID';
            plan.label = 'Payment received and ticket';
            plan.guestKind = 'APPROVED';
            plan.payment = paid;
        } else if (status == 'Approved' && openLink != null) {
            plan.kind = 'PAYLINK';
            plan.label = 'Payment link';
            plan.payment = openLink;
        } else if (status == 'Approved') {
            plan.note = 'Approved but unpaid, and the payment link has run out. The customer can pay again from My tickets.';
        } else if (status == 'Pending Approval') {
            plan.note = 'Waiting for approval. There is no ticket to send yet.';
        } else {
            plan.note = 'This booking is ' + (status == null ? 'not active' : status.toLowerCase()) + ', so no ticket is sent.';
        }
        return plan;
    }

    private static void giveSeatsBack(Id eventId, Decimal seats) {
        List<Product2> events = [SELECT Id, Max_Seats__c, Remaining_Seats__c FROM Product2 WHERE Id = :eventId FOR UPDATE];
        if (events.isEmpty()) {
            return;
        }
        Product2 ev = events[0];
        Decimal next = (ev.Remaining_Seats__c == null ? 0 : ev.Remaining_Seats__c) + seats;
        if (ev.Max_Seats__c != null && next > ev.Max_Seats__c) {
            next = ev.Max_Seats__c;
        }
        update new Product2(Id = ev.Id, Remaining_Seats__c = next);
    }

    // setMessage so the text reaches the page (and tests) instead of "Script-thrown exception"
    private static AuraHandledException fail(String msg) {
        AuraHandledException e = new AuraHandledException(msg);
        e.setMessage(msg);
        return e;
    }

    // A note on the case that only the team sees.
    private static void note(Id caseId, String text) {
        insert new CaseComment(ParentId = caseId, CommentBody = text.left(4000), IsPublished = false);
    }
}
