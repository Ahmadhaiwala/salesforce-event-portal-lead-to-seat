// The visitor's profile on the public registration page: sign up, log in and keep the details.
//
// A profile is the visitor's email, the answer to "What is your pet's name?" and the details from the sign-up form.
// The pet name is the proof it is really them when they come back: it is never stored as text, only as a salted,
// repeatedly hashed value, and it is compared after the same clean-up (case, spaces and punctuation ignored).
// Five wrong answers in a row lock the profile for 15 minutes, so the answer cannot be guessed by trying names.
//
// A good log in (or a new sign up) hands the page a random code. The page keeps it for the visit and shows it when it
// saves changed details, so the pet name does not have to be asked again for every edit. Only a hash of the code is stored.
//
// Every call needs the visit pass from the security check, like booking, so a script cannot try profiles in bulk.
// A wrong answer is returned as a result (ok = false) and not thrown: a thrown error would undo the count of tries.
// "without sharing" and API 62.0 for the same guest-user reasons as RegistrationHandler.
public without sharing class ProfileService {

    @TestVisible private static final Integer MAX_TRIES = 5;
    @TestVisible private static final Integer LOCK_MINUTES = 15;
    @TestVisible private static final Integer SESSION_HOURS = 12;
    private static final Integer HASH_ROUNDS = 200;
    private static final Integer MAX_DETAILS = 9000;
    private static final Pattern EMAIL_PATTERN = Pattern.compile('^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)*\\.[A-Za-z]{2,}$');
    private static final String NO_MATCH = 'That email and pet name do not match a profile. Please try again.';

    public class Result {
        @AuraEnabled public Boolean ok = false;
        // what to tell the visitor when ok is false
        @AuraEnabled public String message;
        // the code the page keeps for this visit (see saveDetails)
        @AuraEnabled public String token;
        // the saved details as JSON (log in only)
        @AuraEnabled public String details;
    }

    @AuraEnabled
    public static Result signUp(String email, String petName, String details, String visitPass) {
        guard(visitPass);
        Result r = new Result();
        String mail = cleanEmail(email);
        String pet = cleanPet(petName);
        if (mail == null) {
            r.message = 'Please enter a valid email address.';
            return r;
        }
        if (pet == null) {
            r.message = 'Please enter your pet’s name (at least 2 letters or numbers).';
            return r;
        }
        if (!detailsValid(details)) {
            r.message = 'Those details could not be saved. Please check them and try again.';
            return r;
        }
        if (![SELECT Id FROM Portal_Profile__c WHERE Email__c = :mail LIMIT 1].isEmpty()) {
            r.message = 'There is already a profile for this email. Please log in with your pet’s name instead.';
            return r;
        }
        String salt = randomText();
        String token = randomText();
        insert new Portal_Profile__c(
            Email__c = mail,
            Pet_Name_Salt__c = salt,
            Pet_Name_Hash__c = hash(salt, pet),
            Session_Hash__c = hash(salt, token),
            Session_Expires__c = Datetime.now().addHours(SESSION_HOURS),
            Failed_Tries__c = 0,
            Details_Json__c = details
        );
        r.ok = true;
        r.token = token;
        return r;
    }

    @AuraEnabled
    public static Result logIn(String email, String petName, String visitPass) {
        guard(visitPass);
        Result r = new Result();
        String mail = cleanEmail(email);
        String pet = cleanPet(petName);
        if (mail == null || pet == null) {
            r.message = NO_MATCH;
            return r;
        }
        List<Portal_Profile__c> found = [
            SELECT Id, Pet_Name_Salt__c, Pet_Name_Hash__c, Failed_Tries__c, Locked_Until__c, Details_Json__c
            FROM Portal_Profile__c WHERE Email__c = :mail LIMIT 1
        ];
        if (found.isEmpty()) {
            r.message = NO_MATCH;
            return r;
        }
        Portal_Profile__c p = found[0];
        if (p.Locked_Until__c != null && p.Locked_Until__c > Datetime.now()) {
            r.message = lockedMessage(p.Locked_Until__c);
            return r;
        }
        if (hash(p.Pet_Name_Salt__c, pet) != p.Pet_Name_Hash__c) {
            Integer tries = (p.Failed_Tries__c == null ? 0 : Integer.valueOf(p.Failed_Tries__c)) + 1;
            if (tries >= MAX_TRIES) {
                p.Failed_Tries__c = 0;
                p.Locked_Until__c = Datetime.now().addMinutes(LOCK_MINUTES);
                update p;
                r.message = lockedMessage(p.Locked_Until__c);
            } else {
                p.Failed_Tries__c = tries;
                update p;
                r.message = NO_MATCH;
            }
            return r;
        }
        String token = randomText();
        p.Failed_Tries__c = 0;
        p.Locked_Until__c = null;
        p.Session_Hash__c = hash(p.Pet_Name_Salt__c, token);
        p.Session_Expires__c = Datetime.now().addHours(SESSION_HOURS);
        update p;
        r.ok = true;
        r.token = token;
        r.details = p.Details_Json__c;
        return r;
    }

    // Replaces the saved details. The code from the last good log in (or sign up) must be shown.
    @AuraEnabled
    public static Result saveDetails(String email, String token, String details, String visitPass) {
        guard(visitPass);
        Result r = new Result();
        String mail = cleanEmail(email);
        if (mail == null || String.isBlank(token) || !detailsValid(details)) {
            r.message = 'Those details could not be saved. Please log in again.';
            return r;
        }
        List<Portal_Profile__c> found = [
            SELECT Id, Pet_Name_Salt__c, Session_Hash__c, Session_Expires__c
            FROM Portal_Profile__c WHERE Email__c = :mail LIMIT 1
        ];
        if (found.isEmpty() || found[0].Session_Hash__c == null || found[0].Session_Expires__c == null
            || found[0].Session_Expires__c < Datetime.now()
            || hash(found[0].Pet_Name_Salt__c, token) != found[0].Session_Hash__c) {
            r.message = 'Please log in again to save your details.';
            return r;
        }
        found[0].Details_Json__c = details;
        update found[0];
        r.ok = true;
        return r;
    }

    // ---------- helpers ----------

    private static void guard(String visitPass) {
        String problem = TurnstileVerifier.checkVisit(visitPass);
        if (problem != null) {
            AuraHandledException e = new AuraHandledException(problem);
            e.setMessage(problem);
            throw e;
        }
    }

    // trimmed, lower case, and a real-looking address; otherwise null
    private static String cleanEmail(String email) {
        if (String.isBlank(email)) {
            return null;
        }
        String mail = email.trim().toLowerCase();
        return mail.length() <= 255 && EMAIL_PATTERN.matcher(mail).matches() ? mail : null;
    }

    // "  Bruno! " and "bruno" are the same answer: lower case, letters and numbers only. Null when too short or too long.
    @TestVisible
    private static String cleanPet(String petName) {
        if (petName == null || petName.length() > 60) {
            return null;
        }
        String pet = petName.toLowerCase().replaceAll('[^\\p{L}\\p{N}]', '');
        return pet.length() >= 2 ? pet : null;
    }

    // the details must be a JSON object of a sensible size
    private static Boolean detailsValid(String details) {
        if (String.isBlank(details) || details.length() > MAX_DETAILS) {
            return false;
        }
        try {
            return JSON.deserializeUntyped(details) instanceof Map<String, Object>;
        } catch (Exception e) {
            return false;
        }
    }

    private static String lockedMessage(Datetime until) {
        Long ms = until.getTime() - Datetime.now().getTime();
        Integer mins = Integer.valueOf(ms / 60000) + 1;
        return 'Too many wrong answers. Please try again in ' + mins + ' minute' + (mins == 1 ? '' : 's') + '.';
    }

    private static String randomText() {
        return EncodingUtil.convertToHex(Crypto.generateAesKey(192));
    }

    @TestVisible
    private static String hash(String salt, String value) {
        Blob b = Blob.valueOf(salt + '|' + value);
        for (Integer i = 0; i < HASH_ROUNDS; i++) {
            b = Crypto.generateDigest('SHA-256', b);
        }
        return EncodingUtil.base64Encode(b);
    }
}
