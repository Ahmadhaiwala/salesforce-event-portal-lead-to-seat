// Gives every email that already has a Contact a portal profile whose pet name is "cat", so existing people can
// log in at once (email + "cat"). Each run makes up to 30 profiles and skips emails that already have one:
// run it again until it prints "0 left". New visitors create their own profile on the site.
// Details come from the newest Contact of each email (the same fields the sign up form asks for).
Set<String> have = new Set<String>();
for (Portal_Profile__c p : [SELECT Email__c FROM Portal_Profile__c]) {
    have.add(p.Email__c.toLowerCase());
}
Map<String, Contact> newest = new Map<String, Contact>();
for (Contact c : [
    SELECT FirstName, LastName, Email, Phone, Title, Qualification__c, Years_of_Experience__c, Account.Name
    FROM Contact WHERE Email != null ORDER BY CreatedDate DESC LIMIT 2000
]) {
    String e = c.Email.trim().toLowerCase();
    if (!have.contains(e) && !newest.containsKey(e)) {
        newest.put(e, c);
    }
}
String pass = TurnstileVerifier.makeVisitPass();
Integer made = 0, skipped = 0;
for (String e : newest.keySet()) {
    if (made >= 30) { break; }
    Contact c = newest.get(e);
    String acct = c.Account == null ? '' : c.Account.Name;
    Boolean individual = String.isBlank(acct) || acct.endsWith('(Individual)');
    Map<String, Object> d = new Map<String, Object>{
        'firstName' => c.FirstName == null ? '' : c.FirstName,
        'lastName' => c.LastName,
        'email' => e,
        'phone' => c.Phone == null ? '' : c.Phone,
        'jobTitle' => c.Title == null ? '' : c.Title,
        'qualification' => c.Qualification__c == null ? '' : c.Qualification__c,
        'accountType' => individual ? 'Individual' : 'Company',
        'company' => individual ? '' : acct,
        'yearsOfExperience' => c.Years_of_Experience__c == null ? null : (Object) Integer.valueOf(c.Years_of_Experience__c)
    };
    ProfileService.Result r = ProfileService.signUp(e, 'cat', JSON.serialize(d), pass);
    if (r.ok) { made++; } else { skipped++; System.debug('skipped ' + e + ': ' + r.message); }
}
System.debug('Made ' + made + ', skipped ' + skipped + ', ' + (newest.size() - made - skipped) + ' left');
