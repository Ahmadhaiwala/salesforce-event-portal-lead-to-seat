/**
 * Backs the "Send reply" action on the Case page: lists the reply templates, renders one for a
 * case, and sends the (possibly edited) text to the customer while logging it on the case.
 */
public with sharing class SupportReplyController {

    private static final Set<String> TEMPLATES = new Set<String>{
        'Reply_Need_More_Info', 'Reply_Resolved', 'Reply_Refund_Update'
    };

    public class ReplyException extends Exception {}

    public class TemplateOption {
        @AuraEnabled public String value;
        @AuraEnabled public String label;
    }

    public class Draft {
        @AuraEnabled public String toAddress;
        @AuraEnabled public String subject;
        @AuraEnabled public String body;
    }

    @AuraEnabled(cacheable=true)
    public static List<TemplateOption> getTemplates() {
        List<TemplateOption> out = new List<TemplateOption>();
        for (EmailTemplate t : [
            SELECT DeveloperName, Name FROM EmailTemplate
            WHERE DeveloperName IN :TEMPLATES AND IsActive = true ORDER BY Name
        ]) {
            TemplateOption o = new TemplateOption();
            o.value = t.DeveloperName;
            o.label = t.Name;
            out.add(o);
        }
        return out;
    }

    @AuraEnabled
    public static Draft getDraft(Id caseId, String templateName) {
        if (!TEMPLATES.contains(templateName)) {
            throw new AuraHandledException('Unknown reply template.');
        }
        Case c = loadCase(caseId);
        EmailTemplate t = [SELECT Id FROM EmailTemplate WHERE DeveloperName = :templateName LIMIT 1];
        Id whoId = c.ContactId != null ? c.ContactId : UserInfo.getUserId();
        Messaging.SingleEmailMessage rendered =
            Messaging.renderStoredEmailTemplate(t.Id, whoId, c.Id);
        Draft d = new Draft();
        d.toAddress = recipientFor(c);
        d.subject = rendered.getSubject();
        d.body = rendered.getPlainTextBody();
        return d;
    }

    @AuraEnabled
    public static void sendReply(Id caseId, String toAddress, String subject, String body) {
        Case c = loadCase(caseId);
        String to = String.isBlank(toAddress) ? null : toAddress.trim();
        if (to == null || !Pattern.matches('[^@\\s,;]+@[^@\\s,;]+\\.[^@\\s,;]+', to)) {
            throw new AuraHandledException('Enter one valid recipient email address.');
        }
        if (String.isBlank(subject) || String.isBlank(body)) {
            throw new AuraHandledException('Subject and message are required.');
        }
        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        mail.setToAddresses(new List<String>{ to });
        mail.setSubject(subject);
        mail.setPlainTextBody(body);
        mail.setSaveAsActivity(false);
        // Send from the org's verified address. A mail sent "from" an agent's own address on a domain we do not
        // control (like example.com) is rejected or spam-foldered by the receiving mail server.
        Id senderId = senderId();
        String fromAddress = UserInfo.getUserEmail();
        if (senderId != null) {
            mail.setOrgWideEmailAddressId(senderId);
            fromAddress = Label.Support_Reply_Sender_Address;
            mail.setReplyTo(fromAddress);
        } else {
            mail.setReplyTo(UserInfo.getUserEmail());
            mail.setSenderDisplayName('Event support');
        }
        try {
            Messaging.SendEmailResult[] res = Messaging.sendEmail(new Messaging.SingleEmailMessage[]{ mail });
            if (!res[0].isSuccess()) {
                throw new ReplyException(res[0].getErrors()[0].getMessage());
            }
        } catch (Exception e) {
            throw new AuraHandledException('Email was not sent: ' + e.getMessage());
        }
        // Log it on the case so the next agent sees what the customer was told.
        insert new EmailMessage(
            ParentId = c.Id,
            RelatedToId = c.Id,
            Subject = subject,
            TextBody = body,
            ToAddress = to,
            FromAddress = fromAddress,
            FromName = senderId != null ? 'Event Team' : UserInfo.getName(),
            Incoming = false,
            Status = '3',
            MessageDate = System.now()
        );
    }

    // The org-wide address is kept in a custom label rather than queried: agent profiles cannot query
    // OrgWideEmailAddress ("sObject type is not supported"). Update the labels in a new org.
    private static Id senderId() {
        String raw = Label.Support_Reply_Sender_Id;
        return String.isBlank(raw) || !Pattern.matches('[a-zA-Z0-9]{15,18}', raw) ? null : (Id) raw;
    }

    private static Case loadCase(Id caseId) {
        List<Case> rows = [
            SELECT Id, ContactId, Contact.Email, SuppliedEmail FROM Case WHERE Id = :caseId LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException('Case not found.');
        }
        return rows[0];
    }

    private static String recipientFor(Case c) {
        if (c.ContactId != null && String.isNotBlank(c.Contact.Email)) {
            return c.Contact.Email;
        }
        return c.SuppliedEmail;
    }
}
