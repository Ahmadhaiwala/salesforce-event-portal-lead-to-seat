/**
 * Email to Case: an email sent to the support address (the Email Service "SupportInbound", see
 * scripts/apex/seed-email-to-case.apex) becomes a Case, or an update to the case it answers.
 *
 *   a reply to an earlier case   The subject carries the case number ("... [00001234]" in the replies agents send,
 *                                "... case 00001234" in the "We got your request" email). When the sender is that
 *                                case's own customer, the email is logged on the case (Incoming) and a case that was
 *                                "Waiting on customer" goes back to "Working". Their reply is not a response by us, so
 *                                the First Response timer is untouched (an incoming email is not a response by us).
 *                                A reply to a CLOSED case opens a new case linked to it as its parent.
 *   anything else                A new case through SupportCaseService.make, the same path as the Help form, so the
 *                                topic routing (assignment rule), priority, booking link, daily limit, timers and the
 *                                "We got your request" email all work the same. Origin = Email. The topic is guessed
 *                                from keywords (topicFor); no match = Other, which goes to General Support.
 *
 * Safety:
 *   - automatic mail (out-of-office, bounces, newsletters, no-reply senders, our own sender) is ignored, so two robots
 *     cannot write to each other forever,
 *   - a booking is linked only when it belongs to the sender's email (SupportCaseService does that),
 *   - a sender over the daily limit adds to their latest open case instead of making another, or is dropped,
 *   - an email that cannot be used is dropped quietly; only a real error asks the mail server to bounce it.
 *
 * "without sharing": the email service runs as a fixed user and must find any customer's case by number.
 */
global without sharing class SupportInboundEmail implements Messaging.InboundEmailHandler {

    private static final Pattern CASE_NUMBER = Pattern.compile('(?i)(?:\\[|\\bcase\\s+#?)(\\d{8})\\]?');
    private static final Pattern REGISTRATION_REF = Pattern.compile('(?i)\\bREG-\\d{3,}\\b');
    private static final String WAITING_ON_CUSTOMER = 'Waiting on customer';
    private static final Integer MAX_ATTACHMENTS = 5;
    private static final Integer MAX_ATTACHMENT_BYTES = 5 * 1024 * 1024;
    private static final Set<String> ROBOT_SENDERS = new Set<String>{
        'mailer-daemon', 'postmaster', 'no-reply', 'noreply', 'donotreply', 'do-not-reply', 'bounce', 'bounces'
    };

    global Messaging.InboundEmailResult handleInboundEmail(Messaging.InboundEmail email, Messaging.InboundEnvelope envelope) {
        Messaging.InboundEmailResult result = new Messaging.InboundEmailResult();
        result.success = true;
        try {
            process(email);
        } catch (AuraHandledException e) {
            System.debug('SupportInboundEmail: dropped an email: ' + e.getMessage());
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'SupportInboundEmail: ' + e.getMessage() + ' ' + e.getStackTraceString());
            result.success = false;
            result.message = 'We could not log your email. Please use the Help form on the website instead.';
        }
        return result;
    }

    @TestVisible
    private static void process(Messaging.InboundEmail email) {
        String sender = email.fromAddress == null ? '' : email.fromAddress.trim().toLowerCase();
        if (sender == '' || isAutomatic(sender, email)) {
            return;
        }
        String subject = email.subject == null ? '' : email.subject.trim();
        String body = bodyOf(email);

        // 1. an answer to a case of this customer
        Case existing = caseNamedIn(subject);
        if (existing != null && isCustomerOf(existing, sender)) {
            if (!existing.IsClosed) {
                addToCase(existing, sender, email, body);
                return;
            }
            makeCase(sender, email, subject, body, existing.Id);
            return;
        }
        // 2. a new request
        makeCase(sender, email, subject, body, null);
    }

    // ---------- new case ----------
    private static void makeCase(String sender, Messaging.InboundEmail email, String subject, String body, Id followUpOf) {
        if (SupportCaseService.overDailyLimit(sender)) {
            // too many already: add to the latest open case of this sender, otherwise drop
            List<Case> open = [
                SELECT Id, Status FROM Case WHERE SuppliedEmail = :sender AND IsClosed = false ORDER BY CreatedDate DESC LIMIT 1
            ];
            if (!open.isEmpty()) {
                addToCase(open[0], sender, email, body);
            }
            return;
        }
        // a body too short to mean anything ("hi") is replaced by the subject, which SupportCaseService needs at least 5 characters of
        String text = body.length() < 5 ? subject : body;
        SupportCaseService.CaseInput input = new SupportCaseService.CaseInput();
        input.email = sender;
        input.name = email.fromName;
        input.topic = topicFor(subject, body);
        input.message = text.left(SupportCaseService.MAX_MESSAGE);
        input.ref = refIn(subject + ' ' + body);
        input.origin = 'Email';
        input.subject = cleanSubject(subject);
        SupportCaseService.CaseResult res = SupportCaseService.make(input);
        if (followUpOf != null) {
            update new Case(Id = res.caseId, ParentId = followUpOf);
        }
        logEmail(res.caseId, sender, email, body);
    }

    // ---------- answer on an existing case ----------
    private static void addToCase(Case c, String sender, Messaging.InboundEmail email, String body) {
        logEmail(c.Id, sender, email, body);
        if (c.Status == WAITING_ON_CUSTOMER) {
            update new Case(Id = c.Id, Status = 'Working');
        }
    }

    private static void logEmail(Id caseId, String sender, Messaging.InboundEmail email, String body) {
        EmailMessage m = new EmailMessage(
            ParentId = caseId,
            RelatedToId = caseId,
            Incoming = true,
            Status = '0',
            FromAddress = sender,
            FromName = email.fromName,
            ToAddress = joined(email.toAddresses),
            CcAddress = joined(email.ccAddresses),
            Subject = email.subject == null ? null : email.subject.left(3000),
            TextBody = body == null ? null : body.left(130000),
            HtmlBody = email.htmlBody == null ? null : email.htmlBody.left(130000),
            MessageDate = System.now()
        );
        insert m;
        saveAttachments(caseId, email);
    }

    private static void saveAttachments(Id caseId, Messaging.InboundEmail email) {
        try {
            List<ContentVersion> files = new List<ContentVersion>();
            if (email.binaryAttachments != null) {
                for (Messaging.InboundEmail.BinaryAttachment a : email.binaryAttachments) {
                    if (files.size() < MAX_ATTACHMENTS && a.body != null && a.body.size() <= MAX_ATTACHMENT_BYTES) {
                        files.add(file(caseId, a.fileName, a.body));
                    }
                }
            }
            if (email.textAttachments != null) {
                for (Messaging.InboundEmail.TextAttachment a : email.textAttachments) {
                    if (files.size() < MAX_ATTACHMENTS && a.body != null && a.body.length() <= MAX_ATTACHMENT_BYTES) {
                        files.add(file(caseId, a.fileName, Blob.valueOf(a.body)));
                    }
                }
            }
            if (!files.isEmpty()) {
                insert files;
            }
        } catch (Exception e) {
            // a file that cannot be saved must not lose the email
            System.debug(LoggingLevel.ERROR, 'SupportInboundEmail: attachments not saved: ' + e.getMessage());
        }
    }

    private static ContentVersion file(Id caseId, String name, Blob data) {
        String title = String.isBlank(name) ? 'attachment' : name;
        return new ContentVersion(Title = title, PathOnClient = title, VersionData = data, FirstPublishLocationId = caseId);
    }

    // ---------- reading the email ----------
    // The case an email answers, from the number in its subject. Null when there is none.
    private static Case caseNamedIn(String subject) {
        Matcher m = CASE_NUMBER.matcher(subject);
        if (!m.find()) {
            return null;
        }
        List<Case> rows = [
            SELECT Id, IsClosed, Status, SuppliedEmail, Contact.Email FROM Case WHERE CaseNumber = :m.group(1) LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0];
    }

    // Only the customer of a case can add to it by email. A stranger quoting a case number starts a new case.
    private static Boolean isCustomerOf(Case c, String sender) {
        return sender == lower(c.SuppliedEmail) || (c.Contact != null && sender == lower(c.Contact.Email));
    }

    private static Boolean isAutomatic(String sender, Messaging.InboundEmail email) {
        String local = sender.substringBefore('@');
        if (ROBOT_SENDERS.contains(local) || sender == lower(Label.Support_Reply_Sender_Address)) {
            return true;
        }
        if (email.headers != null) {
            for (Messaging.InboundEmail.Header h : email.headers) {
                String name = h.name == null ? '' : h.name.toLowerCase();
                String value = h.value == null ? '' : h.value.trim().toLowerCase();
                if (name == 'auto-submitted' && value != 'no') {
                    return true;
                }
                if (name == 'precedence' && (value == 'bulk' || value == 'junk' || value == 'list' || value == 'auto_reply')) {
                    return true;
                }
                if (name == 'x-autoreply' || name == 'x-autorespond' || name == 'list-id' || name == 'list-unsubscribe') {
                    return true;
                }
            }
        }
        return false;
    }

    // Plain text when the email has it, otherwise the HTML with the tags taken out.
    @TestVisible
    private static String bodyOf(Messaging.InboundEmail email) {
        if (String.isNotBlank(email.plainTextBody)) {
            return email.plainTextBody.trim();
        }
        if (String.isBlank(email.htmlBody)) {
            return '';
        }
        return email.htmlBody
            .replaceAll('(?is)<(script|style)[^>]*>.*?</\\1>', ' ')
            .replaceAll('(?i)<br\\s*/?>|</p>|</div>|</tr>|</li>', '\n')
            .replaceAll('<[^>]+>', ' ')
            .replace('&nbsp;', ' ').replace('&amp;', '&').replace('&lt;', '<').replace('&gt;', '>').replace('&quot;', '"')
            .replaceAll('[ \\t]+', ' ')
            .replaceAll('\\s*\\n\\s*', '\n')
            .trim();
    }

    // "Re: Fwd: Money taken twice" -> "Money taken twice". Null when nothing is left.
    @TestVisible
    private static String cleanSubject(String subject) {
        String s = subject == null ? '' : subject.trim();
        s = s.replaceAll('(?i)^((re|fw|fwd)\\s*:\\s*)+', '').trim();
        return s == '' ? null : s;
    }

    @TestVisible
    private static String refIn(String text) {
        Matcher m = REGISTRATION_REF.matcher(text == null ? '' : text);
        return m.find() ? m.group(0).toUpperCase() : null;
    }

    // Guesses the topic from the words used. The order matters: money first, then access, then seats and bookings.
    @TestVisible
    private static String topicFor(String subject, String body) {
        String t = ((subject == null ? '' : subject) + ' ' + (body == null ? '' : body.left(1500))).toLowerCase();
        if (hasAny(t, new List<String>{ 'payment', 'paid', 'refund', 'charged', 'deducted', 'razorpay', 'money', 'invoice', 'transaction' })) {
            return 'Payment';
        }
        if (hasAny(t, new List<String>{ 'login', 'log in', 'sign in', 'password', 'otp', 'verification code' })) {
            return 'Login';
        }
        if (hasAny(t, new List<String>{ 'seat' })) {
            return 'Seat';
        }
        if (hasAny(t, new List<String>{ 'booking', 'booked', 'cancel', 'reschedule', 'transfer', 'ticket', 'registration' })) {
            return 'Booking change';
        }
        if (hasAny(t, new List<String>{ 'website', 'not loading', 'error', 'bug', 'crash', 'broken', 'not working' })) {
            return 'Website problem';
        }
        if (hasAny(t, new List<String>{ 'event', 'venue', 'parking', 'timing', 'schedule', 'speaker' })) {
            return 'Event question';
        }
        return 'Other';
    }

    private static Boolean hasAny(String text, List<String> words) {
        for (String w : words) {
            if (text.contains(w)) {
                return true;
            }
        }
        return false;
    }

    private static String joined(List<String> addresses) {
        return addresses == null || addresses.isEmpty() ? null : String.join(addresses, '; ').left(4000);
    }

    private static String lower(String s) {
        return s == null ? null : s.trim().toLowerCase();
    }
}
