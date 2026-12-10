// Starter help articles for the FAQ, made as DRAFTS (nothing is visible to visitors until they are published).
// Each article is in one Support Topics category. Channels (who can read it) are set when it is published.
// Safe to run again: an article whose URL name already exists is skipped.
// Row: title, URL name, category, summary, answer (HTML).
String G = 'Support_Topics';
List<List<String>> rows = new List<List<String>>();

rows.add(new List<String>{
    'I paid but my ticket still says unpaid. What should I do?',
    'paid-but-ticket-unpaid',
    'Payments_and_refunds',
    'The bank can take a minute or two to confirm a payment. Here is what to check and when to contact us.',
    '<p>After you pay, the bank confirms the payment to us. This usually takes under a minute, but can take a little longer.</p>'
    + '<ol><li>Wait two minutes, then open <b>My tickets</b> and refresh the page.</li>'
    + '<li>Check that you used the same email you booked with. Tickets are listed by that email.</li>'
    + '<li>Look at the status on your ticket. <b>Paid</b> means we have your payment and your ticket is ready.</li></ol>'
    + '<p>If the money has left your account but the ticket still shows unpaid after ten minutes, tap <b>Get help</b> on your ticket and choose <b>Payment</b>. Include the time you paid. We will check it straight away.</p>'
});

rows.add(new List<String>{
    'How do I find my ticket and its QR code?',
    'find-my-ticket-and-qr-code',
    'Booking_and_tickets',
    'Your ticket and the QR code to show at the door are on the My tickets page.',
    '<ol><li>Open <b>My tickets</b> from the site.</li>'
    + '<li>Enter the email you booked with and choose <b>Show tickets</b>.</li>'
    + '<li>Tap your booking. Its page shows your reference and, for a valid ticket, a QR code.</li></ol>'
    + '<p>Show the QR code at the door. If you see "Not valid yet" instead of a code, the booking is still waiting for approval or payment. See the article about what each booking status means.</p>'
});

rows.add(new List<String>{
    'What does my booking status mean?',
    'what-my-booking-status-means',
    'Booking_and_tickets',
    'Confirmed, Waiting for approval, Payment needed, Not approved and On the interest list explained.',
    '<ul><li><b>Confirmed</b>: your seats are booked. If the event has a price, your ticket is ready once the payment shows as paid.</li>'
    + '<li><b>Waiting for approval</b>: a person is deciding on your request. You will get an email with the answer.</li>'
    + '<li><b>Payment needed</b>: your request was approved. Open the ticket and use <b>Pay now</b> to get your ticket and QR code.</li>'
    + '<li><b>Approved and paid</b>: all done. Your ticket is valid at the door.</li>'
    + '<li><b>Not approved</b>: your request was not accepted. No payment is taken.</li>'
    + '<li><b>On the interest list</b>: the event was full. This is not a ticket, but it tells the organiser people want to come.</li></ul>'
});

rows.add(new List<String>{
    'My request was approved. How do I pay?',
    'how-to-pay-after-approval',
    'Payments_and_refunds',
    'Open the ticket in My tickets and choose Pay now.',
    '<ol><li>Open <b>My tickets</b> and enter the email you booked with.</li>'
    + '<li>Open the booking marked <b>Payment needed</b>.</li>'
    + '<li>Choose <b>Pay now</b> and complete the payment in the window that opens.</li></ol>'
    + '<p>When the payment is confirmed the ticket changes to <b>Approved and paid</b> and the QR code appears. If the payment window does not open, refresh the page and try again.</p>'
});

rows.add(new List<String>{
    'My payment window closed before I finished. What now?',
    'payment-window-expired',
    'Payments_and_refunds',
    'A payment link stays open for 30 minutes. After that the seats are given back and you can book again.',
    '<p>When you start a payment, your seats are held for <b>30 minutes</b>. If the payment is not completed in that time, the hold is released so that other people can book.</p>'
    + '<ul><li>If you were <b>not charged</b>, go back to the event and book again. If the event is full by then you can join the interest list.</li>'
    + '<li>If you were charged and still have no ticket, see the article about paying but seeing an unpaid ticket, or tap <b>Get help</b> on the ticket.</li></ul>'
});

rows.add(new List<String>{
    'I was charged but the seats ran out. Will I get my money back?',
    'charged-but-seats-ran-out',
    'Payments_and_refunds',
    'If the last seats were taken while you were paying, the payment is refunded automatically.',
    '<p>Sometimes two people pay for the last seats at nearly the same moment. If your payment arrived second, we cannot confirm your seats, and your payment is <b>refunded automatically</b> to the way you paid.</p>'
    + '<p>You do not need to do anything. You can join the interest list for the event from its page. Banks decide how long a refund takes to show in your account.</p>'
    + '<p>If you do not see the refund after your bank has had a reasonable time, tap <b>Get help</b>, choose <b>Payment</b> and include your booking reference.</p>'
});

rows.add(new List<String>{
    'How many seats can I book, and how do I add the other guests?',
    'how-many-seats-and-guests',
    'Seats_and_groups',
    'You can book up to 5 seats in one booking and enter each guest\'s details.',
    '<p>One booking can have <b>1 to 5 seats</b>. When you choose more than one seat, the form asks for the details of the other guests. Each guest is listed on the ticket.</p>'
    + '<p>Need more than 5? Make a separate booking, or tap <b>Get help</b> and choose <b>Seat</b> to ask about a larger group.</p>'
});

rows.add(new List<String>{
    'I already booked. How do I add more seats?',
    'add-more-seats-to-a-booking',
    'Seats_and_groups',
    'There is one booking per email for each event. Adding seats makes one more booking under your name.',
    '<p>Each email can have one booking for an event. If you try to book again, the site tells you that you already have seats and asks whether you want to add more.</p>'
    + '<ol><li>Start the booking again with the same email.</li>'
    + '<li>When asked, choose to <b>add seats</b>.</li>'
    + '<li>The extra seats appear as one more booking under your name, with its own reference and payment.</li></ol>'
});

rows.add(new List<String>{
    'What is the interest list?',
    'what-is-the-interest-list',
    'Events_and_venues',
    'When an event is full you can say you are interested. It is not a ticket.',
    '<p>When every seat is taken, you can join the <b>interest list</b> instead. It tells the organiser how many more people want to come.</p>'
    + '<ul><li>It is <b>not a ticket</b> and does not hold a seat.</li><li>No payment is taken.</li>'
    + '<li>You can see it in <b>My tickets</b> marked "On the interest list".</li></ul>'
});

rows.add(new List<String>{
    'I cannot log in to my profile',
    'cannot-log-in-to-my-profile',
    'Account_and_login',
    'Log in with your email and the answer to your security question. Five wrong answers pause the profile for 15 minutes.',
    '<p>Your profile uses your <b>email</b> and the answer to the question <b>"What is your pet\'s name?"</b> that you chose when you signed up.</p>'
    + '<ul><li>Capital letters, spaces and punctuation in the answer do not matter.</li>'
    + '<li>Use the same email you signed up with.</li>'
    + '<li>After <b>5 wrong answers in a row</b> the profile is paused for <b>15 minutes</b>. This protects your details. Wait and try again.</li>'
    + '<li>Once you are logged in, you stay logged in for a while, so you do not have to answer again for every change.</li></ul>'
    + '<p>If you still cannot get in, tap <b>Get help</b> and choose <b>Login</b>.</p>'
});

rows.add(new List<String>{
    'Why does the site ask me for a quick check?',
    'why-the-quick-check',
    'Account_and_login',
    'It is a security check that keeps automated programs from filling the events. Here is what to do if it gets stuck.',
    '<p>Before you book or look up tickets, the site runs a short <b>security check</b>. It stops automated programs from taking seats or trying other people\'s emails. For most people it finishes by itself in a second.</p>'
    + '<p>If it does not finish:</p>'
    + '<ol><li>Refresh the page and try again.</li><li>Turn off any ad or privacy blocker for this site, or try another browser.</li>'
    + '<li>Check that your phone or computer has the correct date and time.</li></ol>'
});

rows.add(new List<String>{
    'How do I add my event to my calendar?',
    'add-event-to-my-calendar',
    'Booking_and_tickets',
    'Open the ticket and choose Add to calendar.',
    '<ol><li>Open <b>My tickets</b> and tap the booking.</li><li>Choose <b>Add to calendar</b> at the top of the page.</li></ol>'
    + '<p>The button appears for events that are still to come and have not been cancelled.</p>'
});

rows.add(new List<String>{
    'What happens if an event is cancelled?',
    'event-cancelled',
    'Events_and_venues',
    'Your ticket shows that the event was cancelled and is no longer valid.',
    '<p>If an event is cancelled, your ticket page says <b>"This event was cancelled"</b> and the ticket is no longer valid at the door.</p>'
    + '<p>If you paid for it, tap <b>Get help</b> on the ticket, choose <b>Payment</b> and include your booking reference. We will look into your payment and reply by email.</p>'
});

rows.add(new List<String>{
    'How do I contact support about my booking?',
    'contact-support',
    'Booking_and_tickets',
    'Use Get help on your ticket so we can see your booking straight away.',
    '<ol><li>Open <b>My tickets</b> and tap the booking you need help with.</li>'
    + '<li>Choose <b>Get help</b> at the top of the page.</li>'
    + '<li>Pick the topic that fits best and describe what happened.</li></ol>'
    + '<p>You will get a case number straight away and our reply by email. Because the request comes from your ticket, we can already see your booking and do not need to ask for a reference.</p>'
});

Set<String> names = new Set<String>();
for (List<String> r : rows) { names.add(r[1]); }
Set<String> have = new Set<String>();
for (Knowledge__kav k : [SELECT UrlName FROM Knowledge__kav WHERE UrlName IN :names AND Language = 'en_US']) {
    have.add(k.UrlName);
}
List<Knowledge__kav> arts = new List<Knowledge__kav>();
List<String> cats = new List<String>();
for (List<String> r : rows) {
    if (have.contains(r[1])) { continue; }
    arts.add(new Knowledge__kav(
        Title = r[0], UrlName = r[1], Summary = r[3], Answer__c = r[4], Language = 'en_US'
    ));
    cats.add(r[2]);
}
insert arts;
List<Knowledge__DataCategorySelection> sel = new List<Knowledge__DataCategorySelection>();
for (Integer i = 0; i < arts.size(); i++) {
    sel.add(new Knowledge__DataCategorySelection(ParentId = arts[i].Id, DataCategoryGroupName = G, DataCategoryName = cats[i]));
}
insert sel;
System.debug('Draft articles made: ' + arts.size() + ', skipped (already there): ' + have.size());
