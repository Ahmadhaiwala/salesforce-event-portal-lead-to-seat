Event__c cloud = [SELECT Id, Start_Date__c FROM Event__c WHERE Name = 'Cloud Expo Bangalore'];
Event__c hack = [SELECT Id, Start_Date__c FROM Event__c WHERE Name = 'Hackathon Night'];
String c1 = 'Interested in: Cloud Expo Bangalore';
String h1 = 'Interested in: Hackathon Night';
// people who are not contacts: they stay leads, one line per event they asked about
List<Lead> leads = new List<Lead>{
    new Lead(FirstName='Tanvi', LastName='Rao', Email='tanvi.rao@demo.example.com', Phone='+91 9810000011', Company='Skyline Media', Title='Business Analyst', Qualification__c='MBA', Years_of_Experience__c=6, Status='Open - Not Contacted', LeadSource='Web', Description=c1),
    new Lead(FirstName='Imran', LastName='Qureshi', Email='imran.qureshi@demo.example.com', Phone='+91 9810000012', Company='Delta Labs', Title='Software Developer', Qualification__c='B.Tech / B.E.', Years_of_Experience__c=3, Status='Open - Not Contacted', LeadSource='Web', Description=c1 + '\n' + h1),
    new Lead(FirstName='Neha', LastName='Kapoor', Email='neha.kapoor@demo.example.com', Phone='+91 9810000013', Company='Kapoor (Individual)', Title='Freelancer', Qualification__c='B.Sc', Years_of_Experience__c=2, Status='Open - Not Contacted', LeadSource='Web', Description=c1),
    new Lead(FirstName='Sahil', LastName='Bhatt', Email='sahil.bhatt@demo.example.com', Phone='+91 9810000014', Company='Bhatt Consulting', Title='Consultant', Qualification__c='M.Tech / M.E.', Years_of_Experience__c=9, Status='Open - Not Contacted', LeadSource='Web', Description=h1)
};
Database.DMLOptions dml = new Database.DMLOptions();
dml.DuplicateRuleHeader.allowSave = true;
Database.insert(leads, dml);
// the lost demand is kept as a Closed Lost opportunity
List<Opportunity> opps = new List<Opportunity>();
for (Lead l : leads) {
    if (l.Description.contains(c1)) opps.add(new Opportunity(Name = (l.FirstName + ' ' + l.LastName + ' - Cloud Expo Bangalore'), StageName='Closed Lost', CloseDate=cloud.Start_Date__c.date(), Description=c1 + ' (event full, special requests off)'));
    if (l.Description.contains(h1)) opps.add(new Opportunity(Name = (l.FirstName + ' ' + l.LastName + ' - Hackathon Night'), StageName='Closed Lost', CloseDate=hack.Start_Date__c.date(), Description=h1 + ' (event full, special requests off)'));
}
// existing contacts who asked too: no lead, only the Closed Lost opportunity linked to them
List<Contact> forCloud = [SELECT Id, FirstName, LastName, AccountId FROM Contact WHERE Email LIKE '%@demo.example.com' AND Id NOT IN (SELECT Contact__c FROM Registration__c WHERE Event__c = :cloud.Id) ORDER BY Email LIMIT 2];
List<Contact> forHack = [SELECT Id, FirstName, LastName, AccountId FROM Contact WHERE Email LIKE '%@demo.example.com' AND Id NOT IN (SELECT Contact__c FROM Registration__c WHERE Event__c = :hack.Id) ORDER BY Email DESC LIMIT 1];
List<Contact> cs = new List<Contact>();
for (Contact c : forCloud) { cs.add(c); opps.add(new Opportunity(Name=c.FirstName + ' ' + c.LastName + ' - Cloud Expo Bangalore', AccountId=c.AccountId, StageName='Closed Lost', CloseDate=cloud.Start_Date__c.date(), Description=c1 + ' (event full, special requests off)')); }
for (Contact c : forHack) { cs.add(c); opps.add(new Opportunity(Name=c.FirstName + ' ' + c.LastName + ' - Hackathon Night', AccountId=c.AccountId, StageName='Closed Lost', CloseDate=hack.Start_Date__c.date(), Description=h1 + ' (event full, special requests off)')); }
insert opps;
List<OpportunityContactRole> ocrs = new List<OpportunityContactRole>();
Integer k = opps.size() - cs.size();
for (Contact c : cs) { ocrs.add(new OpportunityContactRole(OpportunityId=opps.get(k).Id, ContactId=c.Id, Role='Attendee', IsPrimary=true)); k++; }
insert ocrs;
System.debug('D3 leads=' + [SELECT COUNT() FROM Lead] + ' openLeads=' + [SELECT COUNT() FROM Lead WHERE Status = 'Open - Not Contacted'] + ' interestOpps=' + opps.size());
Integer a = [SELECT COUNT() FROM Event__c]; Integer b = [SELECT COUNT() FROM Registration__c]; Integer c = [SELECT COUNT() FROM Registration__c WHERE Status__c = 'Confirmed'];
System.debug('D3 events=' + a + ' regs=' + b + ' confirmed=' + c + ' contacts=' + [SELECT COUNT() FROM Contact] + ' accounts=' + [SELECT COUNT() FROM Account] + ' opps=' + [SELECT COUNT() FROM Opportunity]);
