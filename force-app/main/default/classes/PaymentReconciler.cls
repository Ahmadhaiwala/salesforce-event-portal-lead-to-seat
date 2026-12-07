// The safety net for payments: books anyone who paid at Razorpay but never made it back to the site
// (closed the tab, lost signal) and the webhook did not arrive.
//
// Every few minutes it looks at payments still "Created" from the last few hours and asks Razorpay about each one.
// A paid link is booked exactly as if the visitor had returned (PaymentService.complete); an expired link is marked
// Expired, which also frees its held seats. It is safe to run any number of times, because booking a payment twice
// does nothing the second time.
//
// Start it once (it makes 12 scheduled jobs, one every 5 minutes, and does nothing if they already exist):
//   sf apex run -f scripts/apex/schedule-payment-check.apex -o <org>
// or in Execute Anonymous:  PaymentReconciler.schedule();
//
// One queued job per payment, because a callout cannot follow a save inside one transaction.
// API 62.0 like the other payment classes.
public without sharing class PaymentReconciler implements Schedulable {

    @TestVisible private static final Integer LOOK_BACK_HOURS = 3;
    // links for approved requests last up to 72 hours, so they are watched for longer
    @TestVisible private static final Integer APPROVAL_LOOK_BACK_HOURS = 24 * 4;
    @TestVisible private static final Integer LEAVE_ALONE_SECONDS = 60;   // the visitor's own return gets first go
    @TestVisible private static final Integer MAX_PER_RUN = 40;
    private static final String JOB_PREFIX = 'Razorpay payment check :';

    // ---------- the scheduled run ----------
    public void execute(SchedulableContext ctx) {
        checkOpenPayments();
    }

    // Returns how many payments were handed on to be checked.
    public static Integer checkOpenPayments() {
        if (!PaymentService.config().enabled) {
            return 0;
        }
        Datetime oldest = Datetime.now().addHours(-LOOK_BACK_HOURS);
        Datetime oldestApproval = Datetime.now().addHours(-APPROVAL_LOOK_BACK_HOURS);
        Datetime until = Datetime.now().addSeconds(-LEAVE_ALONE_SECONDS);
        List<Payment__c> open = [
            SELECT Razorpay_Link_Id__c FROM Payment__c
            WHERE Status__c = 'Created' AND Razorpay_Link_Id__c != null AND CreatedDate < :until
              AND (CreatedDate > :oldest OR (Opportunity__c != null AND CreatedDate > :oldestApproval))
            ORDER BY CreatedDate LIMIT :MAX_PER_RUN
        ];
        for (Payment__c p : open) {
            System.enqueueJob(new CheckJob(p.Razorpay_Link_Id__c));
        }
        return open.size();
    }

    // ---------- one payment ----------
    public class CheckJob implements Queueable, Database.AllowsCallouts {
        private String linkId;
        public CheckJob(String linkId) {
            this.linkId = linkId;
        }
        public void execute(QueueableContext ctx) {
            try {
                PaymentService.complete(linkId);
            } catch (Exception e) {
                // Razorpay unreachable or a booking problem: the payment stays as it is and the next run tries again
                System.debug(LoggingLevel.WARN, 'Payment check for ' + linkId + ' failed: ' + e.getMessage());
            }
        }
    }

    // ---------- start it ----------
    // 12 jobs, at :00, :05, :10 ... of every hour. Jobs that already exist are left alone.
    public static Integer schedule() {
        Integer made = 0;
        for (Integer minute = 0; minute < 60; minute += 5) {
            String name = JOB_PREFIX + (minute < 10 ? '0' : '') + minute;
            if ([SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :name] == 0) {
                System.schedule(name, '0 ' + minute + ' * * * ?', new PaymentReconciler());
                made++;
            }
        }
        return made;
    }
}
