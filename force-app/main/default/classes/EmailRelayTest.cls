@IsTest
private class EmailRelayTest {

    // Plays back canned responses in order and remembers what was sent.
    private class SeqMock implements HttpCalloutMock {
        List<HttpResponse> responses = new List<HttpResponse>();
        List<HttpRequest> requests = new List<HttpRequest>();
        Integer next = 0;

        SeqMock add(Integer code, String body, String location) {
            HttpResponse r = new HttpResponse();
            r.setStatusCode(code);
            r.setBody(body);
            if (location != null) {
                r.setHeader('Location', location);
            }
            responses.add(r);
            return this;
        }

        public HttpResponse respond(HttpRequest req) {
            requests.add(req);
            return responses[Math.min(next++, responses.size() - 1)];
        }
    }

    private static EmailRelay.Request req(String to) {
        EmailRelay.Request r = new EmailRelay.Request();
        r.toAddress = to;
        r.subject = 'You are booked';
        r.body = 'Hi there';
        return r;
    }

    private static EmailRelay.Config relayOn() {
        EmailRelay.Config c = new EmailRelay.Config();
        c.enabled = true;
        c.url = 'https://script.google.com/macros/s/test/exec';
        c.secret = 'shh';
        return c;
    }

    @IsTest
    static void relayOffSendsFromSalesforce() {
        Test.startTest();
        EmailRelay.send(new List<EmailRelay.Request>{ req('a@example.com'), req('b@example.com') });
        Integer sent = Limits.getEmailInvocations();
        Test.stopTest();
        System.assertEquals(1, sent, 'one sendEmail call carrying both emails');
    }

    @IsTest
    static void enabledWithoutUrlOrSecretFallsBackToSalesforce() {
        EmailRelay.Config c = relayOn();
        c.secret = null;
        EmailRelay.testConfig = c;
        Test.startTest();
        EmailRelay.send(new List<EmailRelay.Request>{ req('a@example.com') });
        Integer sent = Limits.getEmailInvocations();
        Test.stopTest();
        System.assertEquals(1, sent);
    }

    @IsTest
    static void relayOnPostsToTheWebAppAndFollowsTheRedirect() {
        EmailRelay.testConfig = relayOn();
        SeqMock mock = new SeqMock()
            .add(302, '', 'https://script.googleusercontent.com/macros/echo?x=1')
            .add(200, '{"ok":true,"sent":2,"failed":[]}', null);
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        EmailRelay.send(new List<EmailRelay.Request>{ req('a@example.com'), req('b@example.com') });
        Test.stopTest();

        System.assertEquals(2, mock.requests.size(), 'POST, then GET of the redirect');
        System.assertEquals('POST', mock.requests[0].getMethod());
        System.assert(mock.requests[0].getBody().contains('"secret":"shh"'));
        System.assert(mock.requests[0].getBody().contains('a@example.com'));
        System.assert(mock.requests[0].getBody().contains('b@example.com'));
        System.assertEquals('GET', mock.requests[1].getMethod());
        System.assertEquals(0, Limits.getEmailInvocations(), 'nothing went out the Salesforce way');
    }

    @IsTest
    static void manyEmailsAreSplitIntoChunksOfFifty() {
        EmailRelay.testConfig = relayOn();
        SeqMock mock = new SeqMock().add(200, '{"ok":true,"sent":50,"failed":[]}', null);
        Test.setMock(HttpCalloutMock.class, mock);

        List<EmailRelay.Request> many = new List<EmailRelay.Request>();
        for (Integer i = 0; i < 120; i++) {
            many.add(req('p' + i + '@example.com'));
        }
        Test.startTest();
        EmailRelay.send(many);
        Test.stopTest();

        System.assertEquals(3, mock.requests.size(), '50 + 50 + 20');
    }

    @IsTest
    static void blankAddressesAreSkipped() {
        EmailRelay.testConfig = relayOn();
        SeqMock mock = new SeqMock().add(200, '{"ok":true}', null);
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        EmailRelay.send(new List<EmailRelay.Request>{ req(null), req('  ') });
        Test.stopTest();

        System.assertEquals(0, mock.requests.size());
    }

    @IsTest
    static void failuresThrowSoTheJobShowsAsFailed() {
        EmailRelay.Config c = relayOn();
        EmailRelay.Message m = new EmailRelay.Message();
        m.toAddress = 'a@example.com';
        m.subject = 's';
        m.body = 'b';
        List<EmailRelay.Message> one = new List<EmailRelay.Message>{ m };

        // 1. the relay says it could not send
        Test.setMock(HttpCalloutMock.class, new SeqMock().add(200, '{"ok":false,"error":"unauthorized"}', null));
        assertFails(c, one, 'did not send everything');

        // 2. an HTTP error
        Test.setMock(HttpCalloutMock.class, new SeqMock().add(500, 'oops', null));
        assertFails(c, one, 'HTTP 500');

        // 3. Google's sign-in page (HTML) because the deployment is not open to Anyone
        Test.setMock(HttpCalloutMock.class, new SeqMock().add(200, '<html>Sign in</html>', null));
        assertFails(c, one, 'did not answer with JSON');
    }

    private static void assertFails(EmailRelay.Config c, List<EmailRelay.Message> msgs, String expected) {
        try {
            EmailRelay.deliver(c, msgs);
            System.assert(false, 'should have thrown');
        } catch (EmailRelay.EmailRelayException e) {
            System.assert(e.getMessage().contains(expected), e.getMessage());
        }
    }

    @IsTest
    static void configIsOffInTests() {
        System.assertEquals(false, EmailRelay.config().enabled);
    }
}
