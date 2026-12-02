// Adds interest-list entries for the two full events that take no special requests.
// Run after 2-events-and-bookings.apex. Run with: sf apex run -f scripts/apex/demo/3-interest-list.apex -o <org>
//
// People who are not contacts stay Leads (one "Interested in" line per event). Everyone who asked also leaves a
// Closed Lost opportunity with status "Interest List", which keeps the lost demand in the numbers.
Product2 cloud = [SELECT Id, Start_Date__c FROM Product2 WHERE Name = 'Cloud Expo Bangalore' LIMIT 1];
Product2 hack = [SELECT Id, Start_Date__c FROM Product2 WHERE Name = 'Hackathon Night' LIMIT 1];
String c1 = 'Interested in: Cloud Expo Bangalore';
String h1 = 'Interested in: Hackathon Night';

List<Lead> candidates = new List<Lead>{
    new Lead(FirstName='Tanvi', LastName='Rao', Email='tanvi.rao@demo.example.com', Phone='+91 9810000011', Company='Skyline Media', Title='Business Analyst', Qualification__c='MBA', Years_of_Experience__c=6, Status='Open - Not Contacted', LeadSource='Web', Description=c1),
    new Lead(FirstName='Imran', LastName='Qureshi', Email='imran.qureshi@demo.example.com', Phone='+91 9810000012', Company='Delta Labs', Title='Software Developer', Qualification__c='B.Tech / B.E.', Years_of_Experience__c=3, Status='Open - Not Contacted', LeadSource='Web', Description=c1 + '\n' + h1),
    new Lead(FirstName='Neha', LastName='Kapoor', Email='neha.kapoor@demo.example.com', Phone='+91 9810000013', Company='Kapoor (Individual)', Title='Freelancer', Qualification__c='B.Sc', Years_of_Experience__c=2, Status='Open - Not Contacted', LeadSource='Web', Description=c1),
    new Lead(FirstName='Sahil', LastName='Bhatt', Email='sahil.bhatt@demo.example.com', Phone='+91 9810000014', Company='Bhatt Consulting', Title='Consultant', Qualification__c='M.Tech / M.E.', Years_of_Experience__c=9, Status='Open - Not Contacted', LeadSource='Web', Description=h1)
};
// one lead per person: only add the ones who do not have a lead yet
Set<String> haveLead = new Set<String>();
for (Lead existing : [SELECT Email FROM Lead WHERE Email LIKE '%@demo.example.com']) { haveLead.add(existing.Email.toLowerCase()); }
List<Lead> newLeads = new List<Lead>();
for (Lead l : candidates) { if (!haveLead.contains(l.Email.toLowerCase())) { newLeads.add(l); } }
Database.DMLOptions dml = new Database.DMLOptions();
dml.DuplicateRuleHeader.allowSave = true;
Database.insert(newLeads, dml);

List<Opportunity> opps = new List<Opportunity>();
for (Lead l : candidates) {
    if (l.Description.contains(c1)) {
        opps.add(new Opportunity(Name = l.FirstName + ' ' + l.LastName + ' - Cloud Expo Bangalore', StageName = 'Closed Lost', CloseDate = cloud.Start_Date__c.date(),
            Event__c = cloud.Id, Registration_Status__c = 'Interest List', Description = c1 + ' (event full, special requests off)'));
    }
    if (l.Description.contains(h1)) {
        opps.add(new Opportunity(Name = l.FirstName + ' ' + l.LastName + ' - Hackathon Night', StageName = 'Closed Lost', CloseDate = hack.Start_Date__c.date(),
            Event__c = hack.Id, Registration_Status__c = 'Interest List', Description = h1 + ' (event full, special requests off)'));
    }
}
// existing contacts who asked too: no lead, only the Interest List opportunity linked to them
List<Contact> forCloud = [SELECT Id, FirstName, LastName, AccountId FROM Contact WHERE Email LIKE '%@demo.example.com'
    AND Id NOT IN (SELECT Attendee__c FROM Opportunity WHERE Event__c = :cloud.Id AND Attendee__c != null) ORDER BY Email LIMIT 2];
List<Contact> forHack = [SELECT Id, FirstName, LastName, AccountId FROM Contact WHERE Email LIKE '%@demo.example.com'
    AND Id NOT IN (SELECT Attendee__c FROM Opportunity WHERE Event__c = :hack.Id AND Attendee__c != null) ORDER BY Email DESC LIMIT 1];
for (Contact c : forCloud) {
    opps.add(new Opportunity(Name = c.FirstName + ' ' + c.LastName + ' - Cloud Expo Bangalore', AccountId = c.AccountId, StageName = 'Closed Lost', CloseDate = cloud.Start_Date__c.date(),
        Event__c = cloud.Id, Attendee__c = c.Id, Registration_Status__c = 'Interest List', Description = c1 + ' (event full, special requests off)'));
}
for (Contact c : forHack) {
    opps.add(new Opportunity(Name = c.FirstName + ' ' + c.LastName + ' - Hackathon Night', AccountId = c.AccountId, StageName = 'Closed Lost', CloseDate = hack.Start_Date__c.date(),
        Event__c = hack.Id, Attendee__c = c.Id, Registration_Status__c = 'Interest List', Description = h1 + ' (event full, special requests off)'));
}
insert opps;
System.debug('D3 interestOpps=' + opps.size() + ' leads=' + [SELECT COUNT() FROM Lead] + ' openLeads=' + [SELECT COUNT() FROM Lead WHERE Status = 'Open - Not Contacted']);
System.debug('D3 events=' + [SELECT COUNT() FROM Product2 WHERE Start_Date__c != null]
    + ' confirmed=' + [SELECT COUNT() FROM Opportunity WHERE Registration_Status__c = 'Confirmed']
    + ' pending=' + [SELECT COUNT() FROM Opportunity WHERE Registration_Status__c = 'Pending Approval']
    + ' contacts=' + [SELECT COUNT() FROM Contact] + ' accounts=' + [SELECT COUNT() FROM Account]);
