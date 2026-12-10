@IsTest
private class ProfileServiceTest {

    private static final String DETAILS = '{"firstName":"Mia","lastName":"Rao","email":"mia@prof.test"}';

    @IsTest
    static void signUpStoresTheProfileAndNeverThePetNameAsText() {
        ProfileService.Result r = ProfileService.signUp('Mia@Prof.test ', 'Bruno', DETAILS, null);
        Assert.isTrue(r.ok, 'result: ' + r.message);
        Assert.isNotNull(r.token);
        Portal_Profile__c p = [SELECT Email__c, Pet_Name_Hash__c, Pet_Name_Salt__c, Details_Json__c FROM Portal_Profile__c];
        Assert.areEqual('mia@prof.test', p.Email__c);
        Assert.areEqual(DETAILS, p.Details_Json__c);
        Assert.isFalse(p.Pet_Name_Hash__c.containsIgnoreCase('bruno'));
        Assert.areNotEqual('bruno', p.Pet_Name_Hash__c);
    }

    @IsTest
    static void aSecondSignUpForTheSameEmailIsRefused() {
        ProfileService.signUp('mia@prof.test', 'Bruno', DETAILS, null);
        ProfileService.Result r = ProfileService.signUp('MIA@prof.test', 'Rex', DETAILS, null);
        Assert.isFalse(r.ok);
        Assert.isTrue(r.message.contains('log in'), r.message);
        Assert.areEqual(1, [SELECT COUNT() FROM Portal_Profile__c]);
    }

    @IsTest
    static void signUpChecksTheInput() {
        Assert.isFalse(ProfileService.signUp('not-an-email', 'Bruno', DETAILS, null).ok);
        Assert.isFalse(ProfileService.signUp('mia@prof.test', 'B', DETAILS, null).ok, 'too short');
        Assert.isFalse(ProfileService.signUp('mia@prof.test', '!!', DETAILS, null).ok, 'no letters');
        Assert.isFalse(ProfileService.signUp('mia@prof.test', 'Bruno', 'not json', null).ok);
        Assert.isFalse(ProfileService.signUp('mia@prof.test', 'Bruno', '[1,2]', null).ok);
        Assert.isFalse(ProfileService.signUp('mia@prof.test', 'Bruno', null, null).ok);
        Assert.areEqual(0, [SELECT COUNT() FROM Portal_Profile__c]);
    }

    @IsTest
    static void theRightPetNameLogsInWhateverTheCaseOrSpacing() {
        ProfileService.signUp('mia@prof.test', 'Sir Bruno', DETAILS, null);
        ProfileService.Result r = ProfileService.logIn('MIA@prof.test', '  sir   BRUNO! ', null);
        Assert.isTrue(r.ok, 'result: ' + r.message);
        Assert.areEqual(DETAILS, r.details);
        Assert.isNotNull(r.token);
    }

    @IsTest
    static void aWrongPetNameOrUnknownEmailIsRefusedWithTheSameMessage() {
        ProfileService.signUp('mia@prof.test', 'Bruno', DETAILS, null);
        ProfileService.Result wrong = ProfileService.logIn('mia@prof.test', 'Rex', null);
        ProfileService.Result unknown = ProfileService.logIn('nobody@prof.test', 'Bruno', null);
        Assert.isFalse(wrong.ok);
        Assert.isFalse(unknown.ok);
        Assert.areEqual(wrong.message, unknown.message);
        Assert.isNull(wrong.details);
        Assert.isFalse(ProfileService.logIn('', 'Bruno', null).ok);
        Assert.isFalse(ProfileService.logIn('mia@prof.test', '', null).ok);
    }

    @IsTest
    static void tooManyWrongAnswersLockTheProfileEvenForTheRightOne() {
        ProfileService.signUp('mia@prof.test', 'Bruno', DETAILS, null);
        for (Integer i = 0; i < ProfileService.MAX_TRIES; i++) {
            Assert.isFalse(ProfileService.logIn('mia@prof.test', 'Rex', null).ok);
        }
        ProfileService.Result locked = ProfileService.logIn('mia@prof.test', 'Bruno', null);
        Assert.isFalse(locked.ok, 'the right answer is refused while locked');
        Assert.isTrue(locked.message.contains('Too many'), locked.message);

        // after the lock ends the right answer works again
        Portal_Profile__c p = [SELECT Id FROM Portal_Profile__c];
        p.Locked_Until__c = Datetime.now().addMinutes(-1);
        update p;
        Assert.isTrue(ProfileService.logIn('mia@prof.test', 'Bruno', null).ok);
    }

    @IsTest
    static void aGoodLogInClearsTheWrongAnswerCount() {
        ProfileService.signUp('mia@prof.test', 'Bruno', DETAILS, null);
        ProfileService.logIn('mia@prof.test', 'Rex', null);
        ProfileService.logIn('mia@prof.test', 'Rex', null);
        Assert.areEqual(2, Integer.valueOf([SELECT Failed_Tries__c FROM Portal_Profile__c].Failed_Tries__c));
        Assert.isTrue(ProfileService.logIn('mia@prof.test', 'Bruno', null).ok);
        Assert.areEqual(0, Integer.valueOf([SELECT Failed_Tries__c FROM Portal_Profile__c].Failed_Tries__c));
    }

    @IsTest
    static void detailsAreSavedOnlyWithTheCodeFromTheLastLogIn() {
        ProfileService.Result up = ProfileService.signUp('mia@prof.test', 'Bruno', DETAILS, null);
        String changed = '{"firstName":"Mia","lastName":"Rao","jobTitle":"Dev"}';
        Assert.isTrue(ProfileService.saveDetails('mia@prof.test', up.token, changed, null).ok);
        Assert.areEqual(changed, [SELECT Details_Json__c FROM Portal_Profile__c].Details_Json__c);

        Assert.isFalse(ProfileService.saveDetails('mia@prof.test', 'wrong-code', DETAILS, null).ok);
        Assert.isFalse(ProfileService.saveDetails('mia@prof.test', null, DETAILS, null).ok);
        Assert.isFalse(ProfileService.saveDetails('nobody@prof.test', up.token, DETAILS, null).ok);
        Assert.isFalse(ProfileService.saveDetails('mia@prof.test', up.token, 'junk', null).ok);

        // a new log in replaces the code: the old one stops working
        ProfileService.Result in2 = ProfileService.logIn('mia@prof.test', 'Bruno', null);
        Assert.isFalse(ProfileService.saveDetails('mia@prof.test', up.token, DETAILS, null).ok);
        Assert.isTrue(ProfileService.saveDetails('mia@prof.test', in2.token, DETAILS, null).ok);

        // an expired code is refused
        Portal_Profile__c p = [SELECT Id FROM Portal_Profile__c];
        p.Session_Expires__c = Datetime.now().addMinutes(-1);
        update p;
        Assert.isFalse(ProfileService.saveDetails('mia@prof.test', in2.token, changed, null).ok);
    }

    @IsTest
    static void theVisitPassIsRequiredWhenTheSecurityCheckIsOn() {
        TurnstileVerifier.Config t = new TurnstileVerifier.Config();
        t.enabled = true;
        t.secret = 'secret';
        TurnstileVerifier.testConfig = t;
        try {
            ProfileService.logIn('mia@prof.test', 'Bruno', 'not-a-pass');
            Assert.fail('a log in without a genuine pass is refused');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('security check'), e.getMessage());
        }
        Assert.isTrue(ProfileService.signUp('mia@prof.test', 'Bruno', DETAILS, TurnstileVerifier.makeVisitPass()).ok);
    }
}
