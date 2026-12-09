// Online payment for event seats (Razorpay): "pay first, then book".
//
//   createPayment  checks the seats and works out the price on the SERVER, asks Razorpay for an order (the page
//                  opens Razorpay's payment window on itself with it),
//                  and saves a Payment__c holding the visitor's details. No booking is made yet.
//   complete       the visitor came back: ask Razorpay if the link is paid, then markPaid.
//   markPaid       the one place a payment turns into a booking. Safe to call twice (the visitor's return
//                  and the webhook can both arrive): the Payment__c row is locked, and a payment that is
//                  already Booked just returns its booking. If the seats went before the payment arrived
//                  (two people paying for the last seat), the payment is marked Needs Refund and refunded.
//
// Payments are off until the Razorpay_Config__mdt record named Default has Enabled ticked, so a fresh deploy
// changes nothing for visitors. While off, bookings work exactly as before.
// "without sharing" and API 62.0 for the same guest-user reasons as RegistrationHandler.
public without sharing class PaymentService {

    public class PaymentException extends Exception {}

    public class Config {
        public Boolean enabled = false;
        public String keyId;
        public String keySecret;
        public String webhookSecret;
        public String returnUrl;
    }

    // What the page needs to open the Razorpay payment window on the page itself.
    public class PaymentStart {
        @AuraEnabled public Id paymentId;
        // the payment window opens on our page with these (the Key ID is the public half of the key pair)
        @AuraEnabled public String orderId;
        @AuraEnabled public String keyId;
        @AuraEnabled public Long amountPaise;
        @AuraEnabled public String description;
        @AuraEnabled public String payerName;
        @AuraEnabled public String payerEmail;
        @AuraEnabled public String payUrl;
        @AuraEnabled public Decimal amount;
        // True when the visitor already holds seats for this event: nothing was started, and the page offers to add
        // seats instead (then asks again with addSeats on). existingSeats and registrationRef describe what they hold.
        @AuraEnabled public Boolean alreadyRegistered;
        @AuraEnabled public Integer existingSeats;
        @AuraEnabled public String registrationRef;
    }

    // Tests set this to switch payments on. Without it, tests run with payments off so they do not depend on
    // whatever the org has configured.
    @TestVisible private static Config testConfig;

    @TestVisible private static final Integer LINK_MINUTES = 30;
    private static final Set<String> LIVE_STATUSES = new Set<String>{ 'Confirmed', 'Pending Approval', 'Approved' };

    public static Config config() {
        if (testConfig != null) {
            return testConfig;
        }
        Config c = new Config();
        if (Test.isRunningTest()) {
            return c;
        }
        Razorpay_Config__mdt rec = Razorpay_Config__mdt.getInstance('Default');
        if (rec != null) {
            c.enabled = rec.Enabled__c == true;
            c.keyId = rec.Key_Id__c;
            c.keySecret = rec.Key_Secret__c;
            c.webhookSecret = rec.Webhook_Secret__c;
            c.returnUrl = rec.Return_Url__c;
        }
        return c;
    }

    // True when payments are on AND this event has a ticket price above zero.
    public static Boolean paymentRequired(Id eventId) {
        if (!config().enabled || eventId == null) {
            return false;
        }
        return EventPricing.isPriced(EventPricing.entriesFor(new Set<Id>{ eventId }).get(eventId));
    }

    // ---------- 1. start ----------
    // Makes no booking and saves nothing until Razorpay has made the link (a callout cannot follow a save).
    public static PaymentStart createPayment(RegistrationHandler.CandidateInput input) {
        Config cfg = config();
        if (!cfg.enabled) {
            throw new PaymentException('Online payment is not switched on.');
        }
        if (input == null || String.isBlank(input.firstName) || String.isBlank(input.lastName)
            || String.isBlank(input.email) || input.eventId == null) {
            throw new PaymentException('First name, last name, email and event are required.');
        }
        Integer seats = input.seatCount == null ? 1 : input.seatCount;
        if (seats < 1 || seats > RegistrationHandler.MAX_SEATS_PER_TICKET) {
            throw new PaymentException('Choose between 1 and ' + RegistrationHandler.MAX_SEATS_PER_TICKET + ' seats.');
        }
        String email = input.email.trim().toLowerCase();

        // The event row is locked until this transaction ends, which is after the hold below is saved. Two people
        // starting a payment for the last seat are therefore handled one after the other: the second one sees the
        // first one's hold and is turned away.
        List<Product2> events = [
            SELECT Id, Name, Status__c, IsActive, Remaining_Seats__c FROM Product2 WHERE Id = :input.eventId FOR UPDATE
        ];
        if (events.isEmpty()) {
            throw new PaymentException('Event not found.');
        }
        Product2 ev = events[0];
        if (ev.Status__c != 'Open' || ev.IsActive != true) {
            throw new PaymentException('This event is no longer open.');
        }
        if (ev.Remaining_Seats__c == null || ev.Remaining_Seats__c <= 0) {
            throw new PaymentException('This event is full.');
        }
        // Seats other people are paying for right now are held for them until their payment link runs out.
        Integer held = heldSeats(ev.Id, email);
        Integer free = Integer.valueOf(ev.Remaining_Seats__c) - held;
        if (free < seats) {
            if (held > 0) {
                throw new PaymentException(free > 0
                    ? 'Only ' + free + ' seats are free right now, because others are paying for the rest. Please choose fewer seats, or try again in a few minutes.'
                    : 'The last seats are being held for people who are paying right now. Please try again in a few minutes, in case one is not completed.');
            }
            throw new PaymentException('Only ' + Integer.valueOf(ev.Remaining_Seats__c) + ' seats are left. Please choose fewer seats.');
        }
        PricebookEntry price = EventPricing.entriesFor(new Set<Id>{ ev.Id }).get(ev.Id);
        if (!EventPricing.isPriced(price)) {
            throw new PaymentException('This event is free, so no payment is needed.');
        }
        // Already holds seats for this event? Unless they chose to add more, start nothing and say what they hold.
        List<Opportunity> mine = liveBookings(email, ev.Id);
        if (!mine.isEmpty() && input.addSeats != true) {
            PaymentStart already = new PaymentStart();
            already.alreadyRegistered = true;
            already.existingSeats = seatsIn(mine);
            already.registrationRef = mine[0].Registration_Ref__c;
            return already;
        }
        // Group booking: the guests are checked now, before any money is asked for. A guest who would be refused
        // after payment (bad email, a seat already held) stops the payment here instead.
        RegistrationHandler.checkedGuests(input, email, ev.Id, seats, !mine.isEmpty());

        Decimal amount = price.UnitPrice * seats;
        String reference = 'EVT' + EncodingUtil.convertToHex(Crypto.generateAesKey(128)).left(32);
        Long amountPaise = RazorpayClient.toPaise(amount);
        String description = (seats + (seats == 1 ? ' seat' : ' seats') + ' - ' + ev.Name).left(250);
        String payerName = (input.firstName.trim() + ' ' + input.lastName.trim()).left(100);
        RazorpayClient.PaymentLink link = RazorpayClient.createOrder(amountPaise, reference);

        // keep the form, but not the visit pass (it expires, and the booking made after payment does not need it)
        RegistrationHandler.CandidateInput saved = input;
        saved.visitPass = null;
        Payment__c p = new Payment__c(
            Status__c = 'Created',
            Event__c = ev.Id,
            Seat_Count__c = seats,
            Email__c = email,
            Amount__c = amount,
            Reference__c = reference,
            Razorpay_Link_Id__c = link.id,   // holds the order id here (a payment link id for approved requests)
            Request_JSON__c = JSON.serialize(saved)
        );
        insert p;

        PaymentStart start = new PaymentStart();
        start.paymentId = p.Id;
        start.orderId = link.id;
        start.keyId = cfg.keyId;
        start.amountPaise = amountPaise;
        start.description = description;
        start.payerName = payerName;
        start.payerEmail = email;
        start.amount = amount;
        return start;
    }

    // ---------- 1b. pay for an approved request from My tickets ----------
    // An approved request on a priced event waits, unpaid, for payment (ApprovalPayment). The emailed payment link is
    // one way to pay; this is the other: an order for that booking, paid in the window on the page. Its seats are
    // already taken, so no hold is made. The booking must belong to the email given, be approved and unpaid.
    public static PaymentStart createPaymentForBooking(String email, String ref) {
        Config cfg = config();
        if (!cfg.enabled) {
            throw new PaymentException('Online payment is not switched on.');
        }
        if (String.isBlank(email) || String.isBlank(ref)) {
            throw new PaymentException('Choose the ticket to pay for.');
        }
        String wanted = email.trim().toLowerCase();
        List<Opportunity> found = [
            SELECT Id, Amount, Seat_Count__c, Registration_Status__c, Payment_Status__c, Event__c, Event__r.Name,
                   Event__r.Status__c, Event__r.Start_Date__c, Attendee__r.FirstName, Attendee__r.LastName
            FROM Opportunity WHERE Registration_Ref__c = :ref AND Attendee__r.Email = :wanted LIMIT 1
        ];
        if (found.isEmpty()) {
            throw new PaymentException('We could not find that ticket.');
        }
        Opportunity o = found[0];
        if (o.Payment_Status__c == 'Paid') {
            throw new PaymentException('This ticket is already paid.');
        }
        if (o.Registration_Status__c != 'Approved' || o.Amount == null || o.Amount <= 0) {
            throw new PaymentException('There is nothing to pay for this ticket right now.');
        }
        if (o.Event__r.Status__c == 'Cancelled'
            || (o.Event__r.Start_Date__c != null && o.Event__r.Start_Date__c < Datetime.now())) {
            throw new PaymentException('This event is no longer open for payment.');
        }

        Integer seats = o.Seat_Count__c == null ? 1 : Integer.valueOf(o.Seat_Count__c);
        String reference = 'EVT' + EncodingUtil.convertToHex(Crypto.generateAesKey(128)).left(32);
        Long amountPaise = RazorpayClient.toPaise(o.Amount);
        RazorpayClient.PaymentLink order = RazorpayClient.createOrder(amountPaise, reference);

        // no Request_JSON__c: markPaid sees a payment tied to a booking and settles that booking (ApprovalPayment.settle)
        Payment__c p = new Payment__c(
            Status__c = 'Created', Event__c = o.Event__c, Opportunity__c = o.Id, Seat_Count__c = seats,
            Email__c = wanted, Amount__c = o.Amount, Reference__c = reference, Razorpay_Link_Id__c = order.id
        );
        insert p;

        PaymentStart start = new PaymentStart();
        start.paymentId = p.Id;
        start.orderId = order.id;
        start.keyId = cfg.keyId;
        start.amountPaise = amountPaise;
        start.description = (seats + (seats == 1 ? ' seat' : ' seats') + ' - ' + o.Event__r.Name).left(250);
        start.payerName = ((o.Attendee__r.FirstName == null ? '' : o.Attendee__r.FirstName) + ' ' + o.Attendee__r.LastName).trim().left(100);
        start.payerEmail = wanted;
        start.amount = o.Amount;
        return start;
    }

    // The live bookings made with this email for an event (oldest first), and the seats in them. One booking per
    // email per event, whoever the person is.
    private static List<Opportunity> liveBookings(String email, Id eventId) {
        return [
            SELECT Registration_Ref__c, Seat_Count__c FROM Opportunity
            WHERE Attendee__r.Email = :email AND Event__c = :eventId AND Registration_Status__c IN :LIVE_STATUSES
            ORDER BY CreatedDate
        ];
    }

    private static Integer seatsIn(List<Opportunity> bookings) {
        Integer seats = 0;
        for (Opportunity o : bookings) {
            seats += o.Seat_Count__c == null ? 1 : Integer.valueOf(o.Seat_Count__c);
        }
        return seats;
    }

    // Seats held for payments that are still open: started within the link's lifetime and not finished yet.
    // The same person starting again does not hold seats against themselves. A hold ends by itself when the link
    // runs out, so a visitor who walks away frees their seats without anyone having to clean up.
    @TestVisible
    private static Integer heldSeats(Id eventId, String exceptEmail) {
        Datetime since = Datetime.now().addMinutes(-LINK_MINUTES);
        Decimal total = 0;
        for (AggregateResult r : [
            SELECT SUM(Seat_Count__c) seats FROM Payment__c
            WHERE Event__c = :eventId AND Status__c = 'Created' AND CreatedDate > :since AND Email__c != :exceptEmail
              AND Opportunity__c = null
        ]) {
            total = (Decimal) r.get('seats');
        }
        return total == null ? 0 : Integer.valueOf(total);
    }

    // ---------- 2. the visitor came back ----------
    // Asks Razorpay (not the browser) whether the link was paid. The callout comes first, before any save.
    // One shortcut: a payment already marked Booked was confirmed by Razorpay itself (the webhook or an earlier
    // visit), so the answer is known and the round trip to Razorpay is skipped.
    public static RegistrationHandler.RegistrationResult complete(String linkId) {
        if (String.isNotBlank(linkId)) {
            List<Payment__c> done = [
                SELECT Id, Status__c, Amount__c, Opportunity__c FROM Payment__c
                WHERE Razorpay_Link_Id__c = :linkId AND Status__c = 'Booked' LIMIT 1
            ];
            if (!done.isEmpty() && done[0].Opportunity__c != null) {
                return bookedResult(done[0]);
            }
        }
        RazorpayClient.PaymentLink info = RazorpayClient.getPaymentLink(linkId);
        if (info.status == 'paid') {
            return markPaid(linkId, info.paymentId);
        }
        // An order never runs out by itself (a payment link does), so an unpaid one older than the hold time is
        // treated as expired: the same cleanup follows and its held seats are given back.
        if (info.status == 'created' && String.isNotBlank(linkId) && linkId.startsWith('order_')) {
            Datetime cutoff = Datetime.now().addMinutes(-LINK_MINUTES);
            if ([SELECT COUNT() FROM Payment__c WHERE Razorpay_Link_Id__c = :linkId AND CreatedDate < :cutoff] > 0) {
                info.status = 'expired';
            }
        }
        RegistrationHandler.RegistrationResult res = new RegistrationHandler.RegistrationResult();
        if (info.status == 'expired' || info.status == 'cancelled') {
            List<Payment__c> rows = [
                SELECT Id, Status__c, Event__c, Seat_Count__c, Email__c, Request_JSON__c, Opportunity__c, Razorpay_Link_Id__c
                FROM Payment__c WHERE Razorpay_Link_Id__c = :linkId AND Status__c = 'Created'
            ];
            for (Payment__c r : rows) {
                r.Status__c = info.status == 'expired' ? 'Expired' : 'Cancelled';
            }
            update rows;
            // a link for an approved request: close that booking and give its seats back; any other link was a
            // visitor who never finished, and no booking exists, so one Abandoned opportunity is written for it.
            // An order for an approved request (paid from My tickets) that was not finished only closes itself: the
            // booking keeps waiting, because its emailed payment link is still good.
            List<Payment__c> forApproved = new List<Payment__c>();
            List<Payment__c> forVisitors = new List<Payment__c>();
            for (Payment__c r : rows) {
                if (r.Opportunity__c != null) {
                    if (!(r.Razorpay_Link_Id__c != null && r.Razorpay_Link_Id__c.startsWith('order_'))) {
                        forApproved.add(r);
                    }
                } else {
                    forVisitors.add(r);
                }
            }
            recordAbandoned(forVisitors);
            ApprovalPayment.expire(forApproved);
            res.outcome = 'NOT_PAID';
            res.message = 'The payment was not completed, so nothing was booked. You can try again.';
        } else {
            res.outcome = 'PENDING_PAYMENT';
            res.message = 'We have not received your payment yet.';
        }
        return res;
    }

    // A payment link that ran out (or was cancelled) is a booking nobody finished. No booking exists yet, so one
    // Closed Lost opportunity is written for it: Loss Reason Abandoned, so the lost demand shows in the reports.
    // Never throws: a problem here must not stop the payment row from being closed.
    private static void recordAbandoned(List<Payment__c> rows) {
        if (rows.isEmpty()) {
            return;
        }
        Set<Id> eventIds = new Set<Id>();
        for (Payment__c r : rows) {
            eventIds.add(r.Event__c);
        }
        Map<Id, Product2> events = new Map<Id, Product2>([SELECT Id, Name, Start_Date__c FROM Product2 WHERE Id IN :eventIds]);
        List<Opportunity> lost = new List<Opportunity>();
        for (Payment__c r : rows) {
            Product2 ev = events.get(r.Event__c);
            if (ev == null) {
                continue;
            }
            String who = r.Email__c;
            Contact c;
            try {
                RegistrationHandler.CandidateInput input =
                    (RegistrationHandler.CandidateInput) JSON.deserialize(r.Request_JSON__c, RegistrationHandler.CandidateInput.class);
                who = (input.firstName + ' ' + input.lastName).trim();
                c = RegistrationHandler.existingContact(input);
            } catch (Exception e) {
                // keep the email as the name, with no Contact
            }
            lost.add(new Opportunity(
                Name = (who + ' - ' + ev.Name).left(120),
                AccountId = c == null ? null : c.AccountId,
                Attendee__c = c == null ? null : c.Id,
                CloseDate = Date.today(),
                StageName = 'Closed Lost',
                Event__c = ev.Id,
                Seat_Count__c = r.Seat_Count__c,
                Registration_Status__c = 'Abandoned',
                Loss_Reason__c = 'Abandoned',
                Payment_Status__c = 'Unpaid',
                Description = 'The payment link ran out before the visitor paid.'
            ));
        }
        for (Database.SaveResult sr : Database.insert(lost, false)) {
            if (!sr.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'PaymentService: could not record an abandoned booking: ' + sr.getErrors()[0].getMessage());
            }
        }
    }

    // ---------- 3. money arrived: make the booking ----------
    public static RegistrationHandler.RegistrationResult markPaid(String linkId, String razorpayPaymentId) {
        List<Payment__c> rows = [
            SELECT Id, Status__c, Amount__c, Seat_Count__c, Opportunity__c, Razorpay_Payment_Id__c, Request_JSON__c, Failure_Reason__c
            FROM Payment__c WHERE Razorpay_Link_Id__c = :linkId FOR UPDATE
        ];
        if (rows.isEmpty()) {
            throw new PaymentException('We could not find that payment.');
        }
        Payment__c p = rows[0];
        if (p.Status__c == 'Booked') {
            return bookedResult(p);
        }
        if (p.Status__c == 'Needs Refund' || p.Status__c == 'Refunded') {
            return refundResult(p.Failure_Reason__c);
        }

        p.Status__c = 'Paid';
        p.Razorpay_Payment_Id__c = razorpayPaymentId;
        p.Paid_On__c = Datetime.now();
        update p;

        // If the booking fails half way, undo it all: the money is kept and refunded below.
        Savepoint sp = Database.setSavepoint();
        RegistrationHandler.RegistrationResult res;
        String problem;
        try {
            if (p.Opportunity__c != null && String.isBlank(p.Request_JSON__c)) {
                // payment after approval: the booking exists already
                res = ApprovalPayment.settle(p);
                if (res.outcome != 'BOOKED') {
                    problem = String.isNotBlank(res.message) ? res.message : 'The seats were given back before the payment arrived.';
                }
            } else {
                RegistrationHandler.CandidateInput input =
                    (RegistrationHandler.CandidateInput) JSON.deserialize(p.Request_JSON__c, RegistrationHandler.CandidateInput.class);
                res = RegistrationHandler.registerPaid(input, p);
                if (res.outcome == 'SOLD_OUT') {
                    problem = 'The seats were taken before the payment arrived.';
                } else if (res.outcome != 'BOOKED') {
                    problem = 'You are already registered for this event.';
                }
            }
        } catch (Exception e) {
            problem = 'The booking could not be made: ' + e.getMessage();
        }

        if (problem == null) {
            p.Status__c = 'Booked';
            p.Opportunity__c = res.opportunityId == null ? p.Opportunity__c : res.opportunityId;
            update p;
            return bookedResult(p, res);
        }
        Database.rollback(sp);
        p.Status__c = 'Needs Refund';
        p.Failure_Reason__c = problem.left(255);
        update p;
        System.enqueueJob(new RefundJob(p.Id));
        return refundResult(problem);
    }

    // ---------- refund (the sold-out race) ----------
    // A callout cannot follow a save, so the refund runs in its own transaction.
    public class RefundJob implements Queueable, Database.AllowsCallouts {
        private Id paymentId;
        public RefundJob(Id paymentId) {
            this.paymentId = paymentId;
        }
        public void execute(QueueableContext ctx) {
            List<Payment__c> rows = [
                SELECT Id, Status__c, Amount__c, Razorpay_Payment_Id__c, Failure_Reason__c FROM Payment__c WHERE Id = :paymentId
            ];
            if (rows.isEmpty() || rows[0].Status__c != 'Needs Refund' || String.isBlank(rows[0].Razorpay_Payment_Id__c)) {
                return;
            }
            Payment__c p = rows[0];
            try {
                p.Refund_Id__c = RazorpayClient.refund(p.Razorpay_Payment_Id__c, RazorpayClient.toPaise(p.Amount__c));
                p.Status__c = 'Refunded';
            } catch (Exception e) {
                // stays "Needs Refund" so someone can do it by hand in the Razorpay dashboard
                p.Failure_Reason__c = (p.Failure_Reason__c + ' | Refund failed: ' + e.getMessage()).left(255);
            }
            update p;
        }
    }

    private static RegistrationHandler.RegistrationResult bookedResult(Payment__c p) {
        List<Opportunity> opps = [
            SELECT Id, Registration_Ref__c, Seat_Count__c, Attendee__r.Email, Event__c FROM Opportunity WHERE Id = :p.Opportunity__c
        ];
        RegistrationHandler.RegistrationResult res = new RegistrationHandler.RegistrationResult();
        res.outcome = 'BOOKED';
        if (!opps.isEmpty()) {
            res.opportunityId = opps[0].Id;
            res.registrationName = opps[0].Registration_Ref__c;
            res.seatCount = opps[0].Seat_Count__c == null ? null : Integer.valueOf(opps[0].Seat_Count__c);
            res.guestNames = new List<String>();
            for (Booking_Guest__c g : [
                SELECT First_Name__c, Last_Name__c FROM Booking_Guest__c WHERE Opportunity__c = :opps[0].Id ORDER BY CreatedDate
            ]) {
                res.guestNames.add(((g.First_Name__c == null ? '' : g.First_Name__c + ' ') + g.Last_Name__c).trim());
            }
            // seats added to an earlier booking: say how many they hold in all
            Integer all = seatsIn(liveBookings(opps[0].Attendee__r.Email, opps[0].Event__c));
            if (res.seatCount != null && all > res.seatCount) {
                res.totalSeats = all;
            }
        }
        res.totalPrice = p.Amount__c;
        res.message = 'You are booked! Registration ' + res.registrationName + ' | Seats: ' + res.seatCount;
        return res;
    }

    private static RegistrationHandler.RegistrationResult bookedResult(Payment__c p, RegistrationHandler.RegistrationResult made) {
        made.totalPrice = p.Amount__c;
        return made;
    }

    private static RegistrationHandler.RegistrationResult refundResult(String reason) {
        RegistrationHandler.RegistrationResult res = new RegistrationHandler.RegistrationResult();
        res.outcome = 'REFUND';
        res.message = 'Sorry, we could not book your seats' + (String.isBlank(reason) ? '.' : ': ' + reason)
            + ' Your payment is being refunded.';
        return res;
    }
}
