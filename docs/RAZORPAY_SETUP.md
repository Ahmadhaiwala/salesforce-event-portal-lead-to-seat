# Razorpay payment: setup and testing

Payment is built but **switched off**. Nothing changes for visitors until you finish the steps below.
Everything here uses Razorpay **test mode**: no real money moves.

## How it works

1. A visitor picks seats on a priced event and presses **Pay ₹X for N seats**.
2. The server checks the seats, works out the price itself, asks Razorpay for an **order**, and saves a
   `Payment__c` row holding the visitor's details (the order id is kept in `Razorpay_Link_Id__c`). **No booking exists yet.**
3. Razorpay's payment window **opens on top of the page** (no redirect). The visitor pays in it.
4. The server asks Razorpay "is this order paid?" (it never trusts what the browser says) and then
   books the seats, marks the Opportunity `Payment_Status__c = Paid` and accepts its Quote.
   (Payment links are still used for requests a person approved; those pay from the emailed link and come back to the site.)
5. If the visitor closes the tab after paying, the **webhook** does step 4 instead.
6. If the seats ran out while the visitor was paying, nothing is booked and the payment is refunded.

Free events, events with no price, and special requests on full events do not go through payment.

## Do this once

### 1. Razorpay test account
1. Sign up at razorpay.com and stay in **Test Mode** (toggle at the top of the dashboard).
2. **Account & Settings > API Keys > Generate Test Key.** Copy the **Key ID** (starts `rzp_test_`) and the **Key Secret**.
   The secret is shown once.

### 2. Salesforce: enter the settings (never in git)
Setup > Custom Metadata Types > **Razorpay Config** > Manage Records > **New**, label and name **Default**:

| Field | Value |
|---|---|
| Key ID | `rzp_test_...` |
| Key Secret | the secret |
| Webhook Secret | any long random text you make up (used in step 4) |
| Return URL | `https://orgfarm-c2b5685374-dev-ed.develop.my.site.com/` (the site home page) |
| Enabled | leave **off** until step 5 |

If a `Default` record already exists, edit it instead. The record is not kept in the repo on purpose, so a deploy can
never wipe your keys.

### 3. Let the public site reach the payment classes
The site's guest profile (**Event Registration Profile**) needs access to the Apex classes
`PaymentController` and `RazorpayWebhook`. Setup > Sites (or Digital Experiences > Settings) > Public Access Settings >
Enabled Apex Class Access > Edit > add both.

### 4. Webhook (the safety net if the visitor closes the tab)
Razorpay dashboard > **Account & Settings > Webhooks > Add New Webhook**
- URL: `https://orgfarm-c2b5685374-dev-ed.develop.my.site.com/services/apexrest/razorpay/webhook`
- Secret: the **Webhook Secret** from step 2
- Events: **order.paid** (the payment window on the page) and **payment_link.paid** (approved requests)

This URL is the part most likely to need adjusting: the site type decides whether `/services/apexrest` is reachable
without logging in. Test it (see below). If it is not reachable, the return trip still works; only the "visitor closed
the tab" case is uncovered until the webhook is served from a Salesforce Site instead.

### 4b. The safety net (no webhook needed)
`PaymentReconciler` runs every 5 minutes, asks Razorpay about payments that were started but never confirmed, and books
the ones that were paid (and closes expired ones, freeing their held seats). Start it once:

```powershell
sf apex run -f scripts/apex/schedule-payment-check.apex -o orgfarm-c2b5685374
```

It makes 12 scheduled jobs named `Razorpay payment check :00` to `:55` (Setup > Scheduled Jobs). Running it again adds
nothing. A visitor who pays and closes the tab is booked within about 5 minutes even if the webhook never works.

### 4c. Let the payment window load
The payment window runs Razorpay's script, so the site must trust Razorpay's addresses. The deploy adds them as
Trusted Sites (checkout, api, cdn and lumberjack at razorpay.com). If the window stays blank, check Setup > Trusted URLs
that all four are active, then publish the site again.

### 5. Turn it on
Set **Enabled** on the `Default` record, then **publish the site** so visitors get the new page:

```powershell
sf community publish --name "Event Registration" -o orgfarm-c2b5685374
```

### 6. The org currency
Razorpay charges in INR. The org's currency is USD, so Opportunity and Quote amounts are labelled `$`.
Switch the corporate currency to INR (Setup > Company Settings > Manage Currencies) so the records agree with the site.

## Seats while someone is paying
When a visitor starts a payment, their seats are held for 30 minutes (the life of the payment link). Someone else
trying to pay for the last seats is told to try again in a few minutes. A hold ends by itself when the link runs out, or
when the payment is booked (the seats are then a real booking). The event list does not count held seats, so a card
still shows them as free until someone presses Pay.

## Test it

Use Razorpay's test payment details (dashboard > Test Mode shows them): card `4111 1111 1111 1111`, any future expiry,
any CVV, and the success option on the test bank page.

1. Open the site, pick a **priced** event, choose seats. The button reads **Pay ₹X for N seats**.
2. Pay with the test card. You land back on the site: "Confirming your payment...", then **You're booked!**
3. In Salesforce: a `Payment__c` with Status **Booked**, an Opportunity **Confirmed** with Payment Status **Paid**,
   its Quote **Accepted**, and the event's remaining seats reduced.
4. Close-the-tab case: start a payment, pay, and close the tab on the Razorpay success page. The webhook should still
   book it within a few seconds (Razorpay dashboard > Webhooks shows each delivery and its response code).
5. Sold-out case: set an event to 1 seat left, start two payments, pay both. One books; the other is marked **Needs
   Refund**, then **Refunded** (Refund Id filled in).

## If something is wrong

| You see | Look at |
|---|---|
| Button still says Book | `Enabled` is off, or the site was not published, or the event has no price |
| "Razorpay keys are not set up yet" | Key ID / Key Secret missing on the `Default` record |
| "Razorpay said no (HTTP 401)" | wrong or live-mode key used with test mode |
| Payment page opens but you are never booked | the Return URL, and `Payment__c` status / Failure Reason |
| Webhook shows 400 in Razorpay | Webhook Secret differs from the one on the record, or `Enabled` is off |
| Webhook shows 401/403/404 | the guest profile lacks `RazorpayWebhook` access, or the site does not serve `/services/apexrest` |
| Status **Needs Refund** that stays | the automatic refund failed: refund it in the Razorpay dashboard, then set Status to Refunded |

## Not built yet
- Emailing a payment link when an approver approves a special request (phase 3).
- Refunds on cancellation, reconciliation report, clean-up of seats held by unpaid approved requests (phase 4).
