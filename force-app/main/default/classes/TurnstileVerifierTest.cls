/**
 * Tests for the Turnstile security check: TurnstileVerifier on its own, and as the first step of
 * RegistrationHandler.registerCandidate (a failed check stops the booking before anything is saved).
 */
@IsTest
private class TurnstileVerifierTest {

    private class CloudflareMock implements HttpCalloutMock {
        private Integer status;
        private String body;
        public Integer calls = 0;
        public String lastBody;
        CloudflareMock(Integer status, String body) {
            this.status = status;
            this.body = body;
        }
        public HttpResponse respond(HttpRequest req) {
            calls++;
            lastBody = req.getBody();
            System.assertEquals(TurnstileVerifier.VERIFY_URL, req.getEndpoint());
            System.assertEquals('POST', req.getMethod());
            HttpResponse res = new HttpResponse();
            res.setStatusCode(status);
            res.setBody(body);
            return res;
        }
    }

    private class FailingMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            throw new CalloutException('Cloudflare unreachable');
        }
    }

    private static void turnOn() {
        TurnstileVerifier.Config c = new TurnstileVerifier.Config();
        c.enabled = true;
        c.siteKey = 'site-key';
        c.secret = 'secret-key';
        TurnstileVerifier.testConfig = c;
    }

    private static Product2 makeEvent() {
        Product2 ev = new Product2(
            Name = 'Turnstile Event', IsActive = true, Start_Date__c = System.now().addDays(10),
            Max_Seats__c = 10, Allow_Special_Requests__c = false, Status__c = 'Open');
        insert ev;
        return ev;
    }

    private static RegistrationHandler.CandidateInput makeInput(Id eventId, String pass) {
        RegistrationHandler.CandidateInput i = new RegistrationHandler.CandidateInput();
        i.firstName = 'Tara';
        i.lastName = 'Stile';
        i.email = 'tara.stile@turnstile.test';
        i.eventId = eventId;
        i.seatCount = 1;
        i.visitPass = pass;
        return i;
    }

    @IsTest
    static void offByDefaultInTests_noTokenNeeded() {
        System.assertEquals(null, TurnstileVerifier.check(null));
        System.assertEquals(null, TurnstileVerifier.check('anything'));
    }

    @IsTest
    static void enabled_missingToken_isRefusedWithoutCallingCloudflare() {
        turnOn();
        CloudflareMock mock = new CloudflareMock(200, '{"success":true}');
        Test.setMock(HttpCalloutMock.class, mock);
        System.assertEquals('Please complete the security check.', TurnstileVerifier.check(''));
        System.assertEquals('Please complete the security check.', TurnstileVerifier.check(null));
        System.assertEquals(0, mock.calls);
    }

    @IsTest
    static void enabled_noSecret_isRefused() {
        turnOn();
        TurnstileVerifier.testConfig.secret = null;
        String msg = TurnstileVerifier.check('tok');
        System.assert(msg.contains('not set up'), msg);
    }

    @IsTest
    static void enabled_cloudflareSaysYes_passes_andSendsSecretAndToken() {
        turnOn();
        CloudflareMock mock = new CloudflareMock(200, '{"success":true}');
        Test.setMock(HttpCalloutMock.class, mock);
        System.assertEquals(null, TurnstileVerifier.check('good-token'));
        System.assertEquals(1, mock.calls);
        System.assert(mock.lastBody.contains('secret=secret-key'), mock.lastBody);
        System.assert(mock.lastBody.contains('response=good-token'), mock.lastBody);
    }

    @IsTest
    static void enabled_cloudflareSaysNo_isRefused() {
        turnOn();
        Test.setMock(HttpCalloutMock.class, new CloudflareMock(200, '{"success":false,"error-codes":["invalid-input-response"]}'));
        System.assertEquals('The security check did not pass. Please try again.', TurnstileVerifier.check('bad-token'));
    }

    @IsTest
    static void enabled_cloudflareDown_isRefused() {
        turnOn();
        Test.setMock(HttpCalloutMock.class, new CloudflareMock(500, 'oops'));
        System.assert(TurnstileVerifier.check('tok').startsWith('We could not confirm'));
        Test.setMock(HttpCalloutMock.class, new FailingMock());
        System.assert(TurnstileVerifier.check('tok').startsWith('We could not confirm'));
    }

    @IsTest
    static void settings_hideTheSecret_andNeedTheKey() {
        System.assertEquals(false, RegistrationHandler.getTurnstileSettings().enabled);
        turnOn();
        RegistrationHandler.TurnstileSettings s = RegistrationHandler.getTurnstileSettings();
        System.assertEquals(true, s.enabled);
        System.assertEquals('site-key', s.siteKey);
        TurnstileVerifier.testConfig.siteKey = null;
        System.assertEquals(false, RegistrationHandler.getTurnstileSettings().enabled);
    }

    @IsTest
    static void visitPass_offMeansEveryoneIn() {
        System.assertEquals(true, TurnstileVerifier.isVisitPassValid(null));
        System.assertEquals(true, TurnstileVerifier.isVisitPassValid('open'));
        System.assertNotEquals(null, EventController.getOpenEvents(null));
    }

    @IsTest
    static void visitPass_onMeansOnlyAGenuinePassGetsIn() {
        turnOn();
        String pass = TurnstileVerifier.makeVisitPass();
        System.assertEquals(true, TurnstileVerifier.isVisitPassValid(pass));
        // refused: nothing, junk, the "check off" pass, a changed expiry, a changed signature
        System.assertEquals(false, TurnstileVerifier.isVisitPassValid(null));
        System.assertEquals(false, TurnstileVerifier.isVisitPassValid(''));
        System.assertEquals(false, TurnstileVerifier.isVisitPassValid('open'));
        System.assertEquals(false, TurnstileVerifier.isVisitPassValid('abc.def'));
        List<String> parts = pass.split('\\.');
        String later = String.valueOf(Long.valueOf(parts[0]) + 3600000);
        System.assertEquals(false, TurnstileVerifier.isVisitPassValid(later + '.' + parts[1]));
        System.assertEquals(false, TurnstileVerifier.isVisitPassValid(parts[0] + '.' + parts[1].reverse()));
        // an expired pass (signed correctly, but in the past)
        String past = String.valueOf(Datetime.now().addMinutes(-1).getTime());
        Blob mac = Crypto.generateMac('HmacSHA256', Blob.valueOf(past), Blob.valueOf('secret-key'));
        System.assertEquals(false, TurnstileVerifier.isVisitPassValid(past + '.' + EncodingUtil.convertToHex(mac)));
        // a pass made with another secret
        Blob other = Crypto.generateMac('HmacSHA256', Blob.valueOf(parts[0]), Blob.valueOf('other-secret'));
        System.assertEquals(false, TurnstileVerifier.isVisitPassValid(parts[0] + '.' + EncodingUtil.convertToHex(other)));
    }

    @IsTest
    static void eventList_refusesWithoutAPass_andAllowsWithOne() {
        turnOn();
        try {
            EventController.getOpenEvents(null);
            System.assert(false, 'should have been refused');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('security check'), e.getMessage());
        }
        System.assertNotEquals(null, EventController.getOpenEvents(TurnstileVerifier.makeVisitPass()));
    }

    @IsTest
    static void startVisit_needsAPassedCheck() {
        turnOn();
        Test.setMock(HttpCalloutMock.class, new CloudflareMock(200, '{"success":true}'));
        String pass = RegistrationHandler.startVisit('good-token');
        System.assertEquals(true, TurnstileVerifier.isVisitPassValid(pass));
        Test.setMock(HttpCalloutMock.class, new CloudflareMock(200, '{"success":false}'));
        try {
            RegistrationHandler.startVisit('bad-token');
            System.assert(false, 'should have been refused');
        } catch (AuraHandledException e) {
            System.assertEquals('The security check did not pass. Please try again.', e.getMessage());
        }
    }

    @IsTest
    static void register_withoutAValidPass_savesNothing() {
        Product2 ev = makeEvent();
        turnOn();
        CloudflareMock cf = new CloudflareMock(200, '{"success":true}');
        Test.setMock(HttpCalloutMock.class, cf);
        String forged = String.valueOf(Datetime.now().addMinutes(30).getTime()) + '.deadbeef';
        for (String pass : new List<String>{ null, '', 'open', forged }) {
            try {
                RegistrationHandler.registerCandidate(makeInput(ev.Id, pass));
                System.assert(false, 'should have been refused: ' + pass);
            } catch (AuraHandledException e) {
                System.assertEquals('Your security check has run out. Please complete the security check again.', e.getMessage());
            }
        }
        System.assertEquals(0, cf.calls, 'a pass is checked here, Cloudflare is not asked');
        System.assertEquals(0, [SELECT COUNT() FROM Opportunity WHERE Event__c = :ev.Id]);
        System.assertEquals(0, [SELECT COUNT() FROM Contact WHERE Email = 'tara.stile@turnstile.test']);
        System.assertEquals(0, [SELECT COUNT() FROM Lead WHERE Email = 'tara.stile@turnstile.test']);
    }

    @IsTest
    static void register_withThePass_books_andTheSamePassWorksAgain() {
        Product2 ev = makeEvent();
        Product2 ev2 = makeEvent();
        turnOn();
        CloudflareMock cf = new CloudflareMock(200, '{"success":true}');
        Test.setMock(HttpCalloutMock.class, cf);
        String pass = TurnstileVerifier.makeVisitPass();
        Test.startTest();
        RegistrationHandler.RegistrationResult first = RegistrationHandler.registerCandidate(makeInput(ev.Id, pass));
        RegistrationHandler.RegistrationResult second = RegistrationHandler.registerCandidate(makeInput(ev2.Id, pass));
        Test.stopTest();
        System.assertNotEquals(null, first.opportunityId);
        System.assertNotEquals(null, second.opportunityId);
        System.assertEquals(0, cf.calls, 'no second check during the visit');
    }

    @IsTest
    static void checkVisit_offMeansAnyone_onNeedsAGenuinePass() {
        System.assertEquals(null, TurnstileVerifier.checkVisit(null));
        turnOn();
        System.assertNotEquals(null, TurnstileVerifier.checkVisit(null));
        System.assertEquals(null, TurnstileVerifier.checkVisit(TurnstileVerifier.makeVisitPass()));
        TurnstileVerifier.testConfig.secret = null;
        System.assert(TurnstileVerifier.checkVisit('x').contains('not set up'));
    }
}
