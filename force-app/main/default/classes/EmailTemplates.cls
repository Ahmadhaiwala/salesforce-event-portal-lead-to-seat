// The designed emails of the portal: one function per mail, each giving a subject, an HTML version and a plain
// text version (the plain text is what a mail app shows if it cannot show HTML).
//
//   booked           a seat was confirmed on the spot                      (mint ticket, CONFIRMED)
//   approved         a special request was approved and nothing is to pay  (lavender ticket, APPROVED)
//   rejected         a special request was turned down                     (pink box, no ticket)
//   reminder         the event is tomorrow                                 (lavender ticket, TOMORROW)
//   payRequest       approved, pay to confirm the seats                    (butter ticket, AWAITING PAYMENT, Pay button)
//   paymentReceived  the payment arrived                                   (mint ticket, PAID, receipt)
//
// The look follows the registration wizard of the app: light grey page, white rounded cards, the wizard's pastel
// colours for the ticket, a stub with the registration number torn off by a dashed line, a handwritten "events"
// wordmark, white pills, and black pill buttons. DM Sans is named first; mail apps that do not have it show Segoe UI
// or Arial.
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

    // the wizard's colours
    private static final String INK = '#0B0B0B';
    private static final String MUTED = '#8E8E8E';
    private static final String SOFT = '#6A6A6A';
    private static final String LINE = '#E4E4E4';
    private static final String MINT = '#D9EEE1';
    private static final String LAVENDER = '#DCDAEF';
    private static final String BUTTER = '#F6EBC8';
    private static final String PINK = '#F1D9D9';
    private static final String GREEN = '#2E8B57';
    private static final String AMBER = '#E0A100';
    private static final String BLUE = '#1E6BE6';
    private static final String GREY = '#8E8E8E';
    private static final String FONT = 'font-family:\'DM Sans\',\'Segoe UI\',\'Helvetica Neue\',Arial,sans-serif;';
    private static final String SCRIPT = 'font-family:\'Segoe Script\',\'Brush Script MT\',cursive;';

    // ---------- the six mails ----------
    public static Built booked(Data d) {
        Boolean paid = d.paid == true;
        Built b = new Built();
        b.subject = 'You\'re booked! ' + nz(d.eventName);
        b.html = shell('Your seat for ' + nz(d.eventName) + ' is confirmed.', GREEN, 'Booking confirmed', 'You\'re booked!',
            lead('Hi ' + esc(first(d)) + ', your ' + seatsText(d) + ' confirmed. Here is your ticket.')
            + ticket(d, paid ? 'PAID' : 'CONFIRMED', MINT)
            + note('Keep this email. Show the registration number at check-in.')
            + para('See you there!<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nGreat news! Your seat is confirmed.\n\n' + textDetails(d)
            + '\nPlease keep this registration number for check-in.\n\nSee you there!\nEvent Team';
        return b;
    }

    public static Built approved(Data d) {
        Built b = new Built();
        b.subject = 'Your special request is approved!';
        b.html = shell('Your special request for ' + nz(d.eventName) + ' is approved.', GREEN, 'Request approved', 'Your request is approved',
            lead('Hi ' + esc(first(d)) + ', good news. Your special request has been approved and your seats are reserved.')
            + ticket(d, 'APPROVED', LAVENDER)
            + note('Keep this email. Show the registration number at check-in.')
            + para('See you there!<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nGood news! Your special request has been approved, and your seats are reserved for you.\n\n'
            + textDetails(d) + '\nPlease keep this registration number for check-in.\n\nSee you there!\nEvent Team';
        return b;
    }

    public static Built rejected(Data d) {
        Built b = new Built();
        b.subject = 'About your special request';
        b.html = shell('An update on your request for ' + nz(d.eventName) + '.', GREY, 'Request update', 'About your request',
            lead('Hi ' + esc(first(d)) + ', thank you for your interest in <b style="color:' + INK + ';">' + esc(d.eventName) + '</b>. '
                + 'Unfortunately the event is full and we could not approve your special request this time.')
            + summary(d, PINK)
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
        b.html = shell(nz(d.eventName) + ' starts tomorrow.', BLUE, 'See you tomorrow', nz(d.eventName) + ' is tomorrow',
            lead('Hi ' + esc(first(d)) + ', just a reminder that your event starts tomorrow.')
            + ticket(d, 'TOMORROW', LAVENDER)
            + note('Bring your registration number for check-in.')
            + para('See you tomorrow!<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nJust a reminder: ' + nz(d.eventName) + ' is tomorrow!\n\nStarts: ' + whenText(d.startsAt)
            + '\nRegistration No: ' + nz(d.registrationRef) + '\n\nPlease bring your registration number for check-in.\n\nSee you tomorrow!\nEvent Team';
        return b;
    }

    public static Built payRequest(Data d) {
        Built b = new Built();
        b.subject = 'Your request is approved: please pay to confirm your seats';
        String expiry = d.linkExpiresAt == null ? '' : ' This link works until ' + esc(d.linkExpiresAt.format('d MMM yyyy, h:mm a z')) + '.';
        b.html = shell('Pay ' + money(d.amount, false) + ' to confirm your seats for ' + nz(d.eventName) + '.', AMBER, 'One last step', 'Approved. Pay to confirm',
            lead('Hi ' + esc(first(d)) + ', good news. Your special request has been approved and your ' + seatsText(d) + ' held for you. '
                + 'Pay to confirm ' + (seatCount(d) == 1 ? 'it' : 'them') + '.')
            + ticket(d, 'AWAITING PAYMENT', BUTTER)
            + button('Pay ' + money(d.amount, true) + ' now', d.payUrl)
            + noteCentered('If the payment is not made in time, the seats are given back.' + expiry)
            + para('Your ticket is sent as soon as the payment arrives.<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nGood news! Your special request for ' + nz(d.eventName) + ' has been approved, and your ' + seatsText(d)
            + ' held for you.\n\nTo confirm ' + (seatCount(d) == 1 ? 'it' : 'them') + ', please pay ' + money(d.amount, false) + ' here:\n' + nz(d.payUrl) + '\n\n'
            + (d.linkExpiresAt == null ? '' : 'This link works until ' + d.linkExpiresAt.format('d MMM yyyy, h:mm a z') + '. ')
            + 'If it runs out, the seats are given back.\n\nRegistration No: ' + nz(d.registrationRef) + '\n\nEvent Team';
        return b;
    }

    public static Built paymentReceived(Data d) {
        Built b = new Built();
        b.subject = 'Payment received: you are booked!';
        b.html = shell('We received your payment of ' + money(d.amount, false) + '.', GREEN, 'Payment received', 'Thank you, you\'re booked!',
            lead('Hi ' + esc(first(d)) + ', we have received your payment and your seats are confirmed. Here is your ticket.')
            + ticket(d, 'PAID', MINT)
            + receipt(d)
            + note('Keep this email. Show the registration number at check-in.')
            + para('See you there!<br>Event Team'));
        b.text = 'Hi ' + first(d) + ',\n\nThank you, we have received your payment and your seats are confirmed.\n\n' + textDetails(d)
            + (d.amount == null ? '' : 'Paid: ' + money(d.amount, false) + '\n') + (String.isBlank(d.paymentId) ? '' : 'Payment ID: ' + d.paymentId + '\n')
            + '\nPlease keep this registration number for check-in.\n\nSee you there!\nEvent Team';
        return b;
    }

    // ---------- the building blocks ----------
    // The frame every mail shares: grey page, the "events" wordmark and a status pill on top, a white rounded card.
    private static String shell(String preheader, String dot, String status, String title, String body) {
        return '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
            + '<title>' + esc(title) + '</title>'
            + '<style>@media only screen and (max-width:480px){'
            + '.tk-l,.tk-r{display:block !important;width:100% !important;box-sizing:border-box !important}'
            + '.tk-r{border-left:0 !important;border-top:2px dashed rgba(0,0,0,0.2) !important}'
            + '.pad{padding:22px 18px 18px 18px !important}}</style></head>'
            + '<body style="margin:0;padding:0;background:#F1F1F1;">'
            + '<span style="display:none;max-height:0;overflow:hidden;opacity:0;color:transparent;">' + esc(preheader) + '</span>'
            + '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#F1F1F1;"><tr><td align="center" style="padding:24px 12px;">'
            + '<table role="presentation" width="600" cellpadding="0" cellspacing="0" style="width:100%;max-width:600px;">'
            + '<tr><td style="padding:0 6px 16px 6px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr>'
            + '<td style="' + SCRIPT + 'font-size:30px;line-height:36px;color:' + INK + ';">events</td>'
            + '<td align="right"><span style="display:inline-block;background:#FFFFFF;border:1px solid ' + LINE + ';border-radius:999px;padding:7px 14px;'
            + FONT + 'font-size:12px;font-weight:bold;color:' + INK + ';"><span style="color:' + dot + ';">&#9679;</span>&nbsp; ' + esc(status) + '</span></td>'
            + '</tr></table></td></tr>'
            + '<tr><td class="pad" style="background:#FFFFFF;border-radius:28px;padding:30px 30px 24px 30px;' + FONT + 'font-size:16px;line-height:24px;color:#4A4A4A;">'
            + '<div style="' + FONT + 'font-size:28px;line-height:32px;font-weight:800;letter-spacing:-0.8px;color:' + INK + ';padding-bottom:8px;">' + esc(title) + '</div>'
            + body + '</td></tr>'
            + '<tr><td style="padding:18px 8px 0 8px;' + FONT + 'font-size:12px;line-height:18px;color:' + MUTED + ';text-align:center;">'
            + 'Event Team &middot; You are getting this email because of a booking made with us.<br>Please do not share your registration number.</td></tr>'
            + '</table></td></tr></table></body></html>';
    }

    private static String lead(String html) {
        return '<p style="margin:0 0 20px 0;font-size:15px;line-height:23px;color:' + SOFT + ';">' + html + '</p>';
    }

    private static String para(String html) {
        return '<p style="margin:16px 0 0 0;color:#4A4A4A;">' + html + '</p>';
    }

    private static String note(String html) {
        return '<p style="margin:14px 0 0 0;' + FONT + 'font-size:12.5px;line-height:19px;color:' + MUTED + ';">' + html + '</p>';
    }

    private static String noteCentered(String html) {
        return '<p style="margin:12px 0 0 0;text-align:center;' + FONT + 'font-size:12.5px;line-height:19px;color:' + MUTED + ';">' + html + '</p>';
    }

    // The ticket, like the wizard's: a pastel card, the details on the left, the registration number on a stub on
    // the right that a dashed line tears off. On a narrow phone the stub drops below the details.
    private static String ticket(Data d, String chip, String color) {
        String tagline = String.isBlank(d.tagline) ? '' : '<div style="font-size:13px;line-height:19px;color:#4A4A4A;padding-top:2px;">' + esc(d.tagline) + '</div>';
        String venue = esc(nz(d.venueName)) + (String.isBlank(d.venueAddress) ? '' : '<br><span style="font-size:12px;font-weight:normal;color:#4A4A4A;">' + esc(d.venueAddress) + '</span>');
        Boolean hasAmount = d.amount != null && d.amount > 0;
        String pills = pill(seatCount(d) + (seatCount(d) == 1 ? ' seat' : ' seats')) + (hasAmount ? pill(money(d.amount, true)) : '');
        return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:0;background:' + color + ';border-radius:28px;overflow:hidden;"><tr>'
            + '<td class="tk-l" valign="top" style="padding:22px 24px;">'
            + '<span style="display:inline-block;background:#FFFFFF;border-radius:999px;padding:5px 12px;' + FONT + 'font-size:10.5px;font-weight:bold;letter-spacing:1.2px;color:' + INK + ';">' + esc(chip) + '</span>'
            + '<div style="' + FONT + 'font-size:22px;line-height:27px;font-weight:800;letter-spacing:-0.5px;color:' + INK + ';padding-top:10px;">' + esc(nz(d.eventName)) + '</div>'
            + tagline
            + '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin-top:6px;">'
            + '<tr>' + cell('DATE', dateText(d.startsAt)) + cell('TIME', timeText(d.startsAt)) + '</tr>'
            + '<tr>' + cell('VENUE', venue) + cell('ATTENDEE', esc(nz(d.fullName))) + '</tr></table>'
            + '<div style="padding-top:12px;">' + pills + '</div></td>'
            + '<td class="tk-r" width="170" valign="middle" align="center" style="width:170px;padding:22px 14px;background:#FAFAFA;background:rgba(255,255,255,0.55);border-left:2px dashed rgba(0,0,0,0.2);">'
            + '<div style="' + FONT + 'font-size:10.5px;font-weight:bold;letter-spacing:1.2px;color:' + SOFT + ';">REGISTRATION NO</div>'
            + '<div style="' + FONT + 'font-size:22px;line-height:28px;font-weight:800;letter-spacing:1px;color:' + INK + ';padding-top:6px;">' + esc(nz(d.registrationRef)) + '</div>'
            + '<div style="' + FONT + 'font-size:12px;line-height:18px;color:#4A4A4A;padding-top:8px;">Show this at check-in</div>'
            + '</td></tr></table>';
    }

    private static String cell(String label, String valueHtml) {
        return '<td width="50%" valign="top" style="padding:12px 8px 0 0;">'
            + '<div style="' + FONT + 'font-size:10.5px;font-weight:bold;letter-spacing:1.2px;color:' + SOFT + ';">' + label + '</div>'
            + '<div style="' + FONT + 'font-size:15px;line-height:21px;font-weight:bold;color:' + INK + ';padding-top:2px;">' + valueHtml + '</div></td>';
    }

    private static String pill(String text) {
        return '<span style="display:inline-block;background:#FFFFFF;border-radius:14px;padding:6px 13px;margin:0 8px 6px 0;' + FONT
            + 'font-size:12.5px;font-weight:bold;color:' + INK + ';">' + text + '</span>';
    }

    // A pastel box for mails that carry no ticket.
    private static String summary(Data d, String color) {
        return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:0 0 4px 0;background:' + color + ';border-radius:22px;">'
            + '<tr><td style="padding:18px 22px;' + FONT + 'font-size:14px;line-height:21px;color:#4A4A4A;">'
            + '<b style="font-size:17px;color:' + INK + ';">' + esc(nz(d.eventName)) + '</b><br>' + esc(whenText(d.startsAt)) + '</td></tr></table>';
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
        return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:14px 0 0 0;">' + String.join(rows, '') + '</table>';
    }

    private static String receiptRow(String label, String valueHtml) {
        return '<tr><td style="padding:11px 0;border-bottom:1px solid ' + LINE + ';' + FONT + 'font-size:14px;color:' + SOFT + ';">' + label + '</td>'
            + '<td align="right" style="padding:11px 0;border-bottom:1px solid ' + LINE + ';' + FONT + 'font-size:14px;font-weight:bold;color:' + INK + ';">' + valueHtml + '</td></tr>';
    }

    // A black pill button that is a link (mail apps do not run forms). Only web addresses are linked.
    private static String button(String label, String url) {
        if (String.isBlank(url) || !(url.startsWith('https://') || url.startsWith('http://'))) {
            return '';
        }
        return '<table role="presentation" cellpadding="0" cellspacing="0" align="center" style="margin:22px auto 4px auto;"><tr>'
            + '<td align="center" style="background:' + INK + ';border-radius:999px;">'
            + '<a href="' + esc(url) + '" style="display:inline-block;padding:15px 34px;' + FONT + 'font-size:16px;font-weight:bold;color:#FFFFFF;text-decoration:none;">'
            + esc(label) + '</a></td></tr></table>'
            + '<p style="margin:8px 0 0 0;text-align:center;' + FONT + 'font-size:12px;line-height:18px;color:' + MUTED + ';">Button not working? Copy this link: ' + esc(url) + '</p>';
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

    // "2 seats are" / "1 seat is"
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
