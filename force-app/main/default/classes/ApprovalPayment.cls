// Payment AFTER approval: an approved special request on a priced event is not a free seat. The seats are reserved
// for the person, and they are asked to pay for them before the ticket is issued.
//
//   afterApproval  called by the Opportunity VIP Outcome flow once the approver says yes (seats are already taken off
//                  the event). If payments are on and the booking has a price, the booking moves to "Quote Sent",
//                  unpaid, and a job asks Razorpay for a payment link and emails it. Otherwise (payments off, or a
//                  free event) the booking is simply Closed Won and the flow goes on to issue the ticket as before.
//   RequestJob     makes the payment link (a callout, so its own job) and saves a Payment__c linked to the booking.
//                  The link lasts up to 72 hours, or until the event starts if that is sooner.
//   settle         the payment arrived (PaymentService.markPaid): the booking becomes Closed Won - Paid, its quote is
//                  accepted, the ticket is issued and a confirmation is emailed.
//   expire         the link ran out unpaid (PaymentService.complete): the booking is closed as Abandoned and its
//                  seats go back to the event.
//
// "without sharing" and API 62.0 for the same reasons as the other booking classes.
public without sharing class ApprovalPayment {

    @TestVisible private static final Integer MAX_LINK_HOURS = 72;
    @TestVisible private static final Integer MIN_LINK_MINUTES = 30;

    public class Result {
        @InvocableVariable(label='Payment needed')
        public Boolean needsPayment;
    }

    // ---------- 1. the approver said yes ----------
    @InvocableMethod(label='Approved request: ask for payment or finish'
        description='Payments on and a price: the booking waits for payment and a payment link is emailed. Otherwise the booking is Closed Won. Returns whether payment is needed.')
    public static List<Result> afterApproval(List<Id> bookingIds) {
        Map<Id, Opportunity> bookings = new Map<Id, Opportunity>([
            SELECT Id, Amount, Payment_Status__c FROM Opportunity WHERE Id IN :bookingIds
        ]);
        Boolean paymentsOn = PaymentService.config().enabled;
        List<Result> out = new List<Result>();
        List<Opportunity> changes = new List<Opportunity>();
        List<Id> toAsk = new List<Id>();
        for (Id id : bookingIds) {
            Result r = new Result();
            r.needsPayment = false;
            Opportunity o = bookings.get(id);
            if (o != null) {
                if (paymentsOn && o.Amount != null && o.Amount > 0 && o.Payment_Status__c != 'Paid') {
                    r.needsPayment = true;
                    changes.add(new Opportunity(Id = o.Id, StageName = 'Quote Sent', Payment_Status__c = 'Unpaid'));
                    toAsk.add(o.Id);
                } else {
                    changes.add(new Opportunity(Id = o.Id, StageName = 'Closed Won'));
                }
            }
            out.add(r);
        }
        if (!changes.isEmpty()) {
            update changes;
        }
        for (Id id : toAsk) {
            System.enqueueJob(new RequestJob(id));   // one job each: a callout cannot follow the save of the next one
        }
        return out;
    }

    // ---------- 2. the payment link ----------
    public class RequestJob implements Queueable, Database.AllowsCallouts {
        private Id bookingId;
        public RequestJob(Id bookingId) {
            this.bookingId = bookingId;
        }
        public void execute(QueueableContext ctx) {
            List<Opportunity> found = [
                SELECT Id, Amount, Seat_Count__c, Registration_Ref__c, Registration_Status__c, Payment_Status__c, Event__c,
                       Event__r.Name, Event__r.Start_Date__c, Attendee__r.Email, Attendee__r.FirstName, Attendee__r.LastName
                FROM Opportunity WHERE Id = :bookingId
            ];
            if (found.isEmpty()) {
                return;
            }
            Opportunity o = found[0];
            if (o.Registration_Status__c != 'Approved' || o.Payment_Status__c == 'Paid' || o.Amount == null || o.Amount <= 0
                || String.isBlank(o.Attendee__r.Email)) {
                return;
            }
            // one open link per booking
            if ([SELECT COUNT() FROM Payment__c WHERE Opportunity__c = :o.Id AND Status__c = 'Created'] > 0) {
                return;
            }
            PaymentService.Config cfg = PaymentService.config();
            Integer minutes = linkMinutes(o.Event__r.Start_Date__c);
            String reference = 'EVT' + EncodingUtil.convertToHex(Crypto.generateAesKey(128)).left(32);
            Integer seats = o.Seat_Count__c == null ? 1 : Integer.valueOf(o.Seat_Count__c);
            RazorpayClient.PaymentLink link;
            try {
                link = RazorpayClient.createPaymentLink(
                    RazorpayClient.toPaise(o.Amount), reference,
                    (seats + (seats == 1 ? ' seat' : ' seats') + ' - ' + o.Event__r.Name).left(250),
                    (o.Attendee__r.FirstName + ' ' + o.Attendee__r.LastName).left(100), o.Attendee__r.Email,
                    cfg.returnUrl, minutes);
            } catch (Exception e) {
                // no link: leave a note on the booking so the organizer can see why nobody was asked to pay
                update new Opportunity(Id = o.Id, Description = ('The payment link could not be made: ' + e.getMessage()).left(2000));
                return;
            }
            insert new Payment__c(
                Status__c = 'Created', Event__c = o.Event__c, Opportunity__c = o.Id, Seat_Count__c = seats,
                Email__c = o.Attendee__r.Email.toLowerCase(), Amount__c = o.Amount, Reference__c = reference,
                Razorpay_Link_Id__c = link.id, Pay_Url__c = link.shortUrl
            );

            EmailRelay.Request mail = new EmailRelay.Request();
            mail.toAddress = o.Attendee__r.Email;
            mail.subject = 'Your request is approved: please pay to confirm your seats';
            mail.body = 'Hi ' + o.Attendee__r.FirstName + ',\n\n'
                + 'Good news! Your special request for ' + o.Event__r.Name + ' has been approved, and ' + seats
                + (seats == 1 ? ' seat is' : ' seats are') + ' reserved for you.\n\n'
                + 'To confirm ' + (seats == 1 ? 'it' : 'them') + ', please pay Rs ' + o.Amount.setScale(2) + ' here:\n' + link.shortUrl + '\n\n'
                + 'This link works until ' + Datetime.now().addMinutes(minutes).format('d MMM yyyy, h:mm a z')
                + '. If it runs out, the seats are given back.\n\n'
                + 'Registration No: ' + o.Registration_Ref__c + '\n\nEvent Team';
            EmailRelay.send(new List<EmailRelay.Request>{ mail });
        }
    }

    // The link lasts up to 72 hours, but never past the start of the event.
    @TestVisible
    private static Integer linkMinutes(Datetime eventStart) {
        Integer minutes = MAX_LINK_HOURS * 60;
        if (eventStart != null) {
            Long untilStart = (eventStart.getTime() - Datetime.now().getTime()) / 60000;
            if (untilStart < minutes) {
                minutes = Integer.valueOf(untilStart);
            }
        }
        return Math.max(minutes, MIN_LINK_MINUTES);
    }

    // ---------- 3. the payment arrived ----------
    // Called by PaymentService.markPaid inside its savepoint. SOLD_OUT means the booking is no longer waiting for this
    // payment (its link ran out and the seats went back), so markPaid refunds the money.
    public static RegistrationHandler.RegistrationResult settle(Payment__c p) {
        RegistrationHandler.RegistrationResult res = new RegistrationHandler.RegistrationResult();
        List<Opportunity> found = [
            SELECT Id, Registration_Ref__c, Seat_Count__c, Registration_Status__c, Payment_Status__c, Event__r.Name, Event__r.Start_Date__c,
                   Attendee__r.Email, Attendee__r.FirstName
            FROM Opportunity WHERE Id = :p.Opportunity__c FOR UPDATE
        ];
        if (found.isEmpty() || found[0].Registration_Status__c != 'Approved') {
            res.outcome = 'SOLD_OUT';
            res.message = 'The payment link had run out, so your seats were given back.';
            return res;
        }
        Opportunity o = found[0];
        if (o.Payment_Status__c != 'Paid') {
            update new Opportunity(Id = o.Id, Payment_Status__c = 'Paid', StageName = 'Closed Won - Paid');
            List<Quote> quotes = [SELECT Id FROM Quote WHERE OpportunityId = :o.Id];
            for (Quote q : quotes) {
                q.Status = 'Accepted';
            }
            if (!quotes.isEmpty()) {
                update quotes;
            }
            TicketService.issue(new Set<Id>{ o.Id });
            if (String.isNotBlank(o.Attendee__r.Email)) {
                // they have a seat now, so any open lead for them is closed (same as an approval with nothing to pay)
                List<Lead> openLeads = [
                    SELECT Id FROM Lead
                    WHERE Email = :o.Attendee__r.Email AND Status != 'Closed - Not Converted' AND Status != 'Closed - Converted'
                ];
                for (Lead l : openLeads) {
                    l.Status = 'Closed - Not Converted';
                }
                if (!openLeads.isEmpty()) {
                    update openLeads;
                }
                EmailRelay.Request mail = new EmailRelay.Request();
                mail.toAddress = o.Attendee__r.Email;
                mail.subject = 'Payment received: you are booked!';
                mail.body = 'Hi ' + o.Attendee__r.FirstName + ',\n\n'
                    + 'Thank you, we have received your payment and your seats are confirmed.\n\n'
                    + 'Event: ' + o.Event__r.Name + '\nDate: ' + (o.Event__r.Start_Date__c == null ? '' : o.Event__r.Start_Date__c.format('d MMM yyyy, h:mm a z'))
                    + '\nSeats: ' + (o.Seat_Count__c == null ? 1 : Integer.valueOf(o.Seat_Count__c))
                    + '\nRegistration No: ' + o.Registration_Ref__c + '\n\nPlease keep this registration number for check-in.\n\nSee you there!\nEvent Team';
                EmailRelay.send(new List<EmailRelay.Request>{ mail });
            }
        }
        res.outcome = 'BOOKED';
        res.opportunityId = o.Id;
        res.registrationName = o.Registration_Ref__c;
        res.seatCount = o.Seat_Count__c == null ? null : Integer.valueOf(o.Seat_Count__c);
        res.contactId = null;
        res.message = 'You are booked! Registration ' + o.Registration_Ref__c + ' | Seats: ' + res.seatCount;
        return res;
    }

    // ---------- 4. the link ran out unpaid ----------
    // The booking is closed as Abandoned and its seats go back to the event. Never throws: a problem here must not
    // stop the payment row from being closed.
    public static void expire(List<Payment__c> rows) {
        if (rows == null || rows.isEmpty()) {
            return;
        }
        try {
            Set<Id> oppIds = new Set<Id>();
            for (Payment__c r : rows) {
                oppIds.add(r.Opportunity__c);
            }
            Map<Id, Decimal> seatsBack = new Map<Id, Decimal>();   // event -> seats to give back
            List<Opportunity> closing = new List<Opportunity>();
            for (Opportunity o : [
                SELECT Id, Event__c, Seat_Count__c FROM Opportunity
                WHERE Id IN :oppIds AND Registration_Status__c = 'Approved' AND Payment_Status__c != 'Paid' FOR UPDATE
            ]) {
                closing.add(new Opportunity(Id = o.Id, StageName = 'Closed Lost', Registration_Status__c = 'Abandoned',
                    Loss_Reason__c = 'Abandoned', Payment_Status__c = 'Unpaid'));
                Decimal back = o.Seat_Count__c == null ? 1 : o.Seat_Count__c;
                seatsBack.put(o.Event__c, (seatsBack.containsKey(o.Event__c) ? seatsBack.get(o.Event__c) : 0) + back);
            }
            if (closing.isEmpty()) {
                return;
            }
            update closing;
            List<Product2> events = new List<Product2>();
            for (Product2 ev : [SELECT Id, Max_Seats__c, Remaining_Seats__c FROM Product2 WHERE Id IN :seatsBack.keySet() FOR UPDATE]) {
                Decimal now0 = ev.Remaining_Seats__c == null ? 0 : ev.Remaining_Seats__c;
                Decimal next = now0 + seatsBack.get(ev.Id);
                if (ev.Max_Seats__c != null && next > ev.Max_Seats__c) {
                    next = ev.Max_Seats__c;
                }
                events.add(new Product2(Id = ev.Id, Remaining_Seats__c = next));
            }
            update events;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'ApprovalPayment: could not close an unpaid approved booking: ' + e.getMessage());
        }
    }
}
