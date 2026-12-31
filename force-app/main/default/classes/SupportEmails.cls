// The emails the support side sends to customers. Kept apart from EmailTemplates (the booking mails) so the two can
// change independently. Pure text building, like EmailTemplates; SupportCaseService sends the result through
// BookingEmails.deliver (EmailRelay, so with the Gmail relay on, Google itself sends it and it arrives).
public without sharing class SupportEmails {

    // "We got your request": sent when someone reports a problem from the portal.
    // assignedTo reads like "our Payments Support team" or an agent's name.
    public static EmailTemplates.Built caseReceived(String name, String caseNumber, String topic, String assignedTo, String message) {
        String firstName = String.isBlank(name) ? 'there' : name.trim().substringBefore(' ');
        String who = String.isBlank(assignedTo) ? 'our support team' : assignedTo;
        String snippet = String.isBlank(message) ? '' : (message.length() > 300 ? message.left(300) + '...' : message);
        String num = String.isBlank(caseNumber) ? '' : caseNumber;

        EmailTemplates.Built b = new EmailTemplates.Built();
        b.subject = 'We got your request: case ' + num;
        String font = 'font-family:\'DM Sans\',\'Segoe UI\',\'Helvetica Neue\',Arial,sans-serif;';
        b.html = '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>'
            + '<body style="margin:0;padding:0;background:#F1F1F1;">'
            + '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#F1F1F1;"><tr><td align="center" style="padding:24px 12px;">'
            + '<table role="presentation" width="600" cellpadding="0" cellspacing="0" style="width:100%;max-width:600px;">'
            + '<tr><td style="background:#FFFFFF;border-radius:28px;padding:30px;' + font + 'font-size:16px;line-height:24px;color:#4A4A4A;">'
            + '<div style="' + font + 'font-size:28px;line-height:32px;font-weight:800;letter-spacing:-0.8px;color:#0B0B0B;padding-bottom:8px;">We got your request</div>'
            + '<p style="margin:0 0 20px 0;font-size:15px;line-height:23px;color:#6A6A6A;">Hi ' + esc(firstName)
            + ', thank you for telling us. Your case is assigned to <b>' + esc(who) + '</b> and we will reply by email.</p>'
            + '<div style="background:#DCDAEF;border-radius:18px;padding:16px 18px;font-size:14px;line-height:22px;color:#0B0B0B;">'
            + 'Case number: <b>' + esc(num) + '</b><br>Topic: ' + esc(topic == null ? '' : topic)
            + (String.isBlank(snippet) ? '' : '<br>Your message: ' + esc(snippet)) + '</div>'
            + '<p style="margin:16px 0 0 0;">Please keep the case number if you need to write to us again.<br>Event Team</p>'
            + '</td></tr></table></td></tr></table></body></html>';
        b.text = 'Hi ' + firstName + ',\n\nThank you for telling us. Your case is assigned to ' + who
            + ' and we will reply by email.\n\nCase number: ' + num + '\nTopic: ' + (topic == null ? '' : topic)
            + (String.isBlank(snippet) ? '' : '\nYour message: ' + snippet)
            + '\n\nPlease keep the case number if you need to write to us again.\n\nEvent Team';
        return b;
    }

    private static String esc(String s) {
        return s == null ? '' : s.escapeHtml4();
    }
}
