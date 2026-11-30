/*
 * backfillLeads.apex  -  Company org
 *
 * Creates ONE open Lead for each person who currently has a "Pending Approval" or "Rejected" registration
 * and has no open lead yet. This matches the new behaviour of RegistrationHandler (an open lead for anyone
 * who wanted a seat and did not get one). New registrations get their lead automatically; this only
 * fills in the people who registered before the change.
 *
 * Run:  sf apex run --file scripts/apex/company-org/backfillLeads.apex -o <your-org-alias>
 * Safe to run twice: it skips anyone who already has an open lead.
 * Leads for demo contacts (@demo.example.com) are removed by removeDemoData.apex.
 */
Set<String> haveOpenLead = new Set<String>();
for (Lead l : [SELECT Email FROM Lead WHERE IsConverted = false AND Status != 'Closed - Not Converted' AND Email != null]) {
    haveOpenLead.add(l.Email.toLowerCase());
}

List<Registration__c> regs = [
    SELECT Name, Status__c, Event__r.Name, Contact__c,
           Contact__r.FirstName, Contact__r.LastName, Contact__r.Email, Contact__r.Phone, Contact__r.Title,
           Contact__r.Account.Name, Contact__r.Qualification__c, Contact__r.Years_of_Experience__c
    FROM Registration__c
    WHERE Status__c IN ('Pending Approval', 'Rejected') AND Contact__c != null AND Contact__r.Email != null
    ORDER BY CreatedDate DESC
];

Database.DMLOptions dml = new Database.DMLOptions();
dml.DuplicateRuleHeader.allowSave = true;
dml.DuplicateRuleHeader.runAsCurrentUser = true;
dml.OptAllOrNone = true;

List<Lead> toCreate = new List<Lead>();
Set<String> handled = new Set<String>();
for (Registration__c r : regs) {
    String email = r.Contact__r.Email.toLowerCase();
    if (haveOpenLead.contains(email) || handled.contains(email)) {
        continue;
    }
    handled.add(email);
    toCreate.add(new Lead(
        FirstName = r.Contact__r.FirstName,
        LastName = r.Contact__r.LastName,
        Email = email,
        Phone = r.Contact__r.Phone,
        Title = r.Contact__r.Title,
        Company = r.Contact__r.Account.Name != null ? r.Contact__r.Account.Name : r.Contact__r.LastName + ' (Individual)',
        Qualification__c = r.Contact__r.Qualification__c,
        Years_of_Experience__c = r.Contact__r.Years_of_Experience__c,
        Status = 'Open - Not Contacted',
        LeadSource = 'Web',
        Description = 'Backfilled: ' + r.Status__c + ' - ' + r.Event__r.Name + ' (' + r.Name + ')'
    ));
}

List<Database.SaveResult> results = Database.insert(toCreate, dml);
Integer ok = 0;
for (Database.SaveResult sr : results) {
    if (sr.isSuccess()) { ok++; }
}
System.debug('BACKFILL registrations checked=' + regs.size() + ' leads created=' + ok + ' of ' + toCreate.size());
