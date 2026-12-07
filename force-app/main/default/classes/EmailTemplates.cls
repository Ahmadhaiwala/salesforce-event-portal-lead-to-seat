// The designed emails of the portal: one function per mail, each giving a subject, an HTML version and a plain
// text version (the plain text is what a mail app shows if it cannot show HTML).
//
//   booked           a seat was confirmed on the spot                      (ticket card, CONFIRMED)
//   approved         a special request was approved and nothing is to pay  (ticket card, APPROVED)
//   rejected         a special request was turned down                     (no ticket)
//   reminder         the event is tomorrow                                 (ticket card)
//   payRequest       approved, pay to confirm the seats                    (reservation card, AWAITING PAYMENT)
//   paymentReceived  the payment arrived                                   (ticket card, PAID, receipt)
//
// Pure text building: no queries and no sending, so it is easy to test and to preview. BookingEmails fills the
// Data from the booking and sends the result. HTML uses tables and inline styles because mail apps ignore
// most of the rest. Every value that comes from a record is HTML-escaped.
public without sharing class EmailTemplates {

    public class Data {
        public String firstName;
        public String fullName;
        public String email;
        public String eventName;
        public String tagline;
        public String venueName;
        public String venueAddress;
        public Datetime startsAt;
        public Integer seats;
        public Decimal amount;
        public String registrationRef;
        public String payUrl;          // payRequest
        public Datetime linkExpiresAt; // payRequest
        public String paymentId;       // paymentReceived
        public Datetime paidOn;        // paymentReceived
        public Boolean paid;           // booked: shows PAID instead of CONFIRMED
    }

    public class Built {
        public String subject;
        public String html;
        public String text;
    }

    private static final String INDIGO = '#1f3a8a';
    private static final String GREEN = '#15803d';
    private static final String AMBER = '#b45309';
    private static final String SLATE = '#475569';
    private static final String FONT = 'font-family:Arial,Helvetica,sans-serif;';

    // ---------- the six mails ----------
    public static Built booked(Data d) {
        Boolean paid = d.paid == true;
        Built b = new Built();
        b.subject = 'You\'re booked! ' + nz(d.eventName);
        b.html = shell('Your seat for ' + nz(d.eventName) + ' is confirmed.', GREEN, 'BOOKING CONFIRMED', 'You\'re booked!',
            para('Hi ' + esc(first(d)) + ', your seat' + (seatCount(d) == 1 ? ' is' : 's are') + ' confirmed. Here is your ticket.')
            + ticket(d, paid ? 'PAID' : 'CONFIRMED', GREEN)
            + note('Keep this email. Show the registration number at check-in.')
            + para('See you there!<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nGreat news! Your seat is confirmed.\n\n' + textDetails(d)
            + '\nPlease keep this registration number for check-in.\n\nSee you there!\nEvent Team';
        return b;
    }

    public static Built approved(Data d) {
        Built b = new Built();
        b.subject = 'Your special request is approved!';
        b.html = shell('Your special request for ' + nz(d.eventName) + ' is approved.', GREEN, 'REQUEST APPROVED', 'Your request is approved',
            para('Hi ' + esc(first(d)) + ', good news! Your special request has been approved and your seats are reserved.')
            + ticket(d, 'APPROVED', GREEN)
            + note('Keep this email. Show the registration number at check-in.')
            + para('See you there!<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nGood news! Your special request has been approved, and your seats are reserved for you.\n\n'
            + textDetails(d) + '\nPlease keep this registration number for check-in.\n\nSee you there!\nEvent Team';
        return b;
    }

    public static Built rejected(Data d) {
        Built b = new Built();
        b.subject = 'About your special request';
        b.html = shell('An update on your request for ' + nz(d.eventName) + '.', SLATE, 'REQUEST UPDATE', 'About your special request',
            para('Hi ' + esc(first(d)) + ', thank you for your interest in <b>' + esc(d.eventName) + '</b>.')
            + para('Unfortunately the event is full and we could not approve your special request this time.')
            + summary(d)
            + para('We will let you know about our upcoming events.')
            + para('Best regards,<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nThank you for your interest in ' + nz(d.eventName) + '.\n\n'
            + 'Unfortunately the event is full and we could not approve your special request this time.\n'
            + 'We will let you know about our upcoming events.\n\nBest regards,\nEvent Team';
        return b;
    }

    public static Built reminder(Data d) {
        Built b = new Built();
        b.subject = 'Reminder: ' + nz(d.eventName) + ' is tomorrow';
        b.html = shell(nz(d.eventName) + ' starts tomorrow.', INDIGO, 'SEE YOU TOMORROW', nz(d.eventName) + ' is tomorrow',
            para('Hi ' + esc(first(d)) + ', just a reminder that your event starts tomorrow.')
            + ticket(d, 'TOMORROW', INDIGO)
            + note('Bring your registration number for check-in.')
            + para('See you tomorrow!<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nJust a reminder: ' + nz(d.eventName) + ' is tomorrow!\n\nStarts: ' + whenText(d.startsAt)
            + '\nRegistration No: ' + nz(d.registrationRef) + '\n\nPlease bring your registration number for check-in.\n\nSee you tomorrow!\nEvent Team';
        return b;
    }

    public static Built payRequest(Data d) {
        Built b = new Built();
        b.subject = 'Your request is approved: please pay to confirm your seats';
        String expiry = d.linkExpiresAt == null ? '' : ' This link works until <b>' + esc(d.linkExpiresAt.format('d MMM yyyy, h:mm a z')) + '</b>.';
        b.html = shell('Pay ' + money(d.amount, false) + ' to confirm your seats for ' + nz(d.eventName) + '.', AMBER, 'ONE LAST STEP', 'Approved: please pay to confirm',
            para('Hi ' + esc(first(d)) + ', good news! Your special request has been approved and ' + seatsText(d) + ' held for you. '
                + 'Pay to confirm ' + (seatCount(d) == 1 ? 'it' : 'them') + '.')
            + ticket(d, 'AWAITING PAYMENT', AMBER)
            + button('Pay ' + money(d.amount, true) + ' now', d.payUrl, AMBER)
            + note('If the payment is not made in time, the seats are given back.' + expiry)
            + para('Your ticket is sent as soon as the payment arrives.<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nGood news! Your special request for ' + nz(d.eventName) + ' has been approved, and ' + seatsText(d)
            + ' held for you.\n\nTo confirm ' + (seatCount(d) == 1 ? 'it' : 'them') + ', please pay ' + money(d.amount, false) + ' here:\n' + nz(d.payUrl) + '\n\n'
            + (d.linkExpiresAt == null ? '' : 'This link works until ' + d.linkExpiresAt.format('d MMM yyyy, h:mm a z') + '. ')
            + 'If it runs out, the seats are given back.\n\nRegistration No: ' + nz(d.registrationRef) + '\n\nEvent Team';
        return b;
    }

    public static Built paymentReceived(Data d) {
        Built b = new Built();
        b.subject = 'Payment received: you are booked!';
        b.html = shell('We received your payment of ' + money(d.amount, false) + '.', GREEN, 'PAYMENT RECEIVED', 'Thank you, you\'re booked!',
            para('Hi ' + esc(first(d)) + ', we have received your payment and your seats are confirmed. Here is your ticket.')
            + ticket(d, 'PAID', GREEN)
            + receipt(d)
            + note('Keep this email. Show the registration number at check-in.')
            + para('See you there!<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nThank you, we have received your payment and your seats are confirmed.\n\n' + textDetails(d)
            + (d.amount == null ? '' : 'Paid: ' + money(d.amount, false) + '\n') + (String.isBlank(d.paymentId) ? '' : 'Payment ID: ' + d.paymentId + '\n')
            + '\nPlease keep this registration number for check-in.\n\nSee you there!\nEvent Team';
        return b;
    }

    // ---------- the building blocks ----------
    // The frame every mail shares: a coloured header, a white card, a footer.
    private static String shell(String preheader, String color, String eyebrow, String title, String body) {
        return '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
            + '<title>' + esc(title) + '</title></head>'
            + '<body style="margin:0;padding:0;background:#f3f4f6;">'
            + '<span style="display:none;max-height:0;overflow:hidden;opacity:0;color:transparent;">' + esc(preheader) + '</span>'
            + '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f3f4f6;"><tr><td align="center" style="padding:24px 12px;">'
            + '<table role="presentation" width="600" cellpadding="0" cellspacing="0" style="width:100%;max-width:600px;">'
            + '<tr><td style="padding:0 6px 14px 6px;' + FONT + 'font-size:14px;font-weight:bold;letter-spacing:2px;color:' + INDIGO + ';">EVENT TEAM</td></tr>'
            + '<tr><td style="background:#ffffff;border:1px solid #e5e7eb;border-radius:14px;overflow:hidden;">'
            + '<table role="presentation" width="100%" cellpadding="0" cellspacing="0">'
            + '<tr><td style="background:' + color + ';padding:30px 32px;">'
            + '<div style="' + FONT + 'font-size:12px;font-weight:bold;letter-spacing:2px;color:#ffffff;opacity:0.85;">' + esc(eyebrow) + '</div>'
            + '<div style="' + FONT + 'font-size:28px;line-height:34px;font-weight:bold;color:#ffffff;padding-top:6px;">' + esc(title) + '</div>'
            + '</td></tr>'
            + '<tr><td style="padding:28px 32px 32px 32px;' + FONT + 'font-size:16px;line-height:24px;color:#1f2937;">' + body + '</td></tr>'
            + '</table></td></tr>'
            + '<tr><td style="padding:18px 8px 0 8px;' + FONT + 'font-size:12px;line-height:18px;color:#6b7280;text-align:center;">'
            + 'You are getting this email because of a booking made with Event Team.<br>Please do not share your registration number.</td></tr>'
            + '</table></td></tr></table></body></html>';
    }

    private static String para(String html) {
        return '<p style="margin:0 0 16px 0;">' + html + '</p>';
    }

    private static String note(String html) {
        return '<p style="margin:16px 0;' + FONT + 'font-size:13px;line-height:20px;color:#6b7280;">' + html + '</p>';
    }

    // The ticket: coloured top with the event, a tear line, the details, the registration number.
    private static String ticket(Data d, String badge, String color) {
        String tagline = String.isBlank(d.tagline) ? '' : '<div style="' + FONT + 'font-size:14px;color:#ffffff;opacity:0.9;padding-top:4px;">' + esc(d.tagline) + '</div>';
        String venue = esc(nz(d.venueName)) + (String.isBlank(d.venueAddress) ? '' : '<br><span style="font-size:13px;font-weight:normal;color:#6b7280;">' + esc(d.venueAddress) + '</span>');
        Boolean hasAmount = d.amount != null && d.amount > 0;
        return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:8px 0 6px 0;border:1px solid #e5e7eb;border-radius:12px;overflow:hidden;">'
            + '<tr><td style="background:' + color + ';padding:20px 24px;">'
            + '<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr>'
            + '<td style="' + FONT + 'font-size:20px;line-height:26px;font-weight:bold;color:#ffffff;">' + esc(nz(d.eventName)) + tagline + '</td>'
            + '<td align="right" valign="top" style="white-space:nowrap;"><span style="display:inline-block;background:#ffffff;color:' + color + ';' + FONT
            + 'font-size:11px;font-weight:bold;letter-spacing:1px;padding:5px 10px;border-radius:999px;">' + esc(badge) + '</span></td>'
            + '</tr></table></td></tr>'
            + '<tr><td style="padding:6px 24px 4px 24px;background:#ffffff;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0">'
            + '<tr>' + cell('DATE', dateText(d.startsAt)) + cell('TIME', timeText(d.startsAt)) + '</tr>'
            + '<tr>' + cell('VENUE', venue) + cell('SEATS', String.valueOf(seatCount(d))) + '</tr>'
            + '<tr>' + cell('ATTENDEE', esc(nz(d.fullName))) + cell(hasAmount ? 'TOTAL' : 'EMAIL', hasAmount ? money(d.amount, true) : '<span style="font-size:14px;">' + esc(nz(d.email)) + '</span>') + '</tr>'
            + '</table></td></tr>'
            + '<tr><td style="background:#ffffff;padding:0 24px;"><div style="border-top:2px dashed #d1d5db;font-size:0;line-height:0;">&nbsp;</div></td></tr>'
            + '<tr><td align="center" style="background:#f9fafb;padding:18px 24px 20px 24px;">'
            + '<div style="' + FONT + 'font-size:11px;font-weight:bold;letter-spacing:2px;color:#6b7280;">REGISTRATION NO</div>'
            + '<div style="font-family:\'Courier New\',Courier,monospace;font-size:30px;line-height:38px;font-weight:bold;letter-spacing:4px;color:#111827;padding-top:2px;">'
            + esc(nz(d.registrationRef)) + '</div>'
            + '</td></tr></table>';
    }

    private static String cell(String label, String valueHtml) {
        return '<td width="50%" valign="top" style="padding:12px 8px 8px 0;">'
            + '<div style="' + FONT + 'font-size:11px;font-weight:bold;letter-spacing:1.5px;color:#9ca3af;">' + label + '</div>'
            + '<div style="' + FONT + 'font-size:16px;line-height:22px;font-weight:bold;color:#111827;padding-top:2px;">' + valueHtml + '</div></td>';
    }

    // A small event box for mails that carry no ticket.
    private static String summary(Data d) {
        return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:4px 0 18px 0;background:#f9fafb;border:1px solid #e5e7eb;border-radius:10px;">'
            + '<tr><td style="padding:14px 18px;' + FONT + 'font-size:15px;line-height:22px;color:#374151;">'
            + '<b>' + esc(nz(d.eventName)) + '</b><br>' + esc(whenText(d.startsAt)) + '</td></tr></table>';
    }

    private static String receipt(Data d) {
        List<String> rows = new List<String>();
        if (d.amount != null) {
            rows.add(receiptRow('Amount paid', money(d.amount, true)));
        }
        if (!String.isBlank(d.paymentId)) {
            rows.add(receiptRow('Payment ID', esc(d.paymentId)));
        }
        if (d.paidOn != null) {
            rows.add(receiptRow('Paid on', esc(d.paidOn.format('d MMM yyyy, h:mm a z'))));
        }
        if (rows.isEmpty()) {
            return '';
        }
        return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:14px 0 0 0;border-top:1px solid #e5e7eb;">'
            + String.join(rows, '') + '</table>';
    }

    private static String receiptRow(String label, String valueHtml) {
        return '<tr><td style="padding:10px 0;border-bottom:1px solid #f3f4f6;' + FONT + 'font-size:14px;color:#6b7280;">' + label + '</td>'
            + '<td align="right" style="padding:10px 0;border-bottom:1px solid #f3f4f6;' + FONT + 'font-size:14px;font-weight:bold;color:#111827;">' + valueHtml + '</td></tr>';
    }

    // A button that is a link (mail apps do not run forms). Only web addresses are linked.
    private static String button(String label, String url, String color) {
        if (String.isBlank(url) || !(url.startsWith('https://') || url.startsWith('http://'))) {
            return '';
        }
        return '<table role="presentation" cellpadding="0" cellspacing="0" align="center" style="margin:22px auto 6px auto;"><tr>'
            + '<td align="center" style="background:' + color + ';border-radius:10px;">'
            + '<a href="' + esc(url) + '" style="display:inline-block;padding:15px 34px;' + FONT + 'font-size:17px;font-weight:bold;color:#ffffff;text-decoration:none;">'
            + esc(label) + '</a></td></tr></table>'
            + '<p style="margin:8px 0 0 0;text-align:center;' + FONT + 'font-size:12px;color:#6b7280;">Button not working? Copy this link: ' + esc(url) + '</p>';
    }

    // ---------- small helpers ----------
    private static String esc(String s) {
        return s == null ? '' : s.escapeHtml4();
    }

    private static String nz(String s) {
        return s == null ? '' : s;
    }

    private static String first(Data d) {
        return String.isBlank(d.firstName) ? 'there' : d.firstName;
    }

    private static Integer seatCount(Data d) {
        return d.seats == null || d.seats < 1 ? 1 : d.seats;
    }

    private static String seatsText(Data d) {
        Integer n = seatCount(d);
        return n + (n == 1 ? ' seat is' : ' seats are');
    }

    // forHtml: the rupee sign; plain text and subjects use "Rs" so every mail app shows it.
    private static String money(Decimal amount, Boolean forHtml) {
        if (amount == null) {
            return '';
        }
        // 1798 -> 1,798.00 (written out, because Decimal.format() drops the .00)
        String plain = amount.setScale(2).toPlainString();
        String whole = plain.substringBefore('.');
        String grouped = '';
        while (whole.length() > 3) {
            grouped = ',' + whole.right(3) + grouped;
            whole = whole.left(whole.length() - 3);
        }
        return (forHtml ? '₹' : 'Rs ') + whole + grouped + '.' + plain.substringAfter('.');
    }

    private static String dateText(Datetime d) {
        return d == null ? '' : d.format('EEE, d MMM yyyy');
    }

    private static String timeText(Datetime d) {
        return d == null ? '' : d.format('h:mm a z');
    }

    private static String whenText(Datetime d) {
        return d == null ? '' : d.format('EEE, d MMM yyyy, h:mm a z');
    }

    private static String textDetails(Data d) {
        return 'Event: ' + nz(d.eventName) + '\nDate: ' + whenText(d.startsAt) + '\nSeats: ' + seatCount(d)
            + (String.isBlank(d.venueName) ? '' : '\nVenue: ' + d.venueName) + '\nRegistration No: ' + nz(d.registrationRef) + '\n';
    }
}
