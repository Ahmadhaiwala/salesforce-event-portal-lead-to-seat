// Starts the payment safety net: every 5 minutes it books anyone who paid at Razorpay but never came back to the site.
// Safe to run twice (existing jobs are kept).
// Run with: sf apex run -f scripts/apex/schedule-payment-check.apex -o <org>
System.debug('SCHED made ' + PaymentReconciler.schedule() + ' new scheduled jobs');
