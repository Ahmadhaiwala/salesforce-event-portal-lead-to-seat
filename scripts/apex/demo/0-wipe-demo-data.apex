// Removes ONLY the demo data, so the demo can be loaded again from scratch:
//   - every event booking and interest-list entry (Opportunities that have an Event)
//   - the demo events (Product2 records that have a Start Date; ordinary products have none) and the Event Tickets price book
//     (the quotes and ticket lines go with their bookings)
//   - the demo people (everyone @demo.example.com), their leads and their companies
// Run with: sf apex run -f scripts/apex/demo/0-wipe-demo-data.apex -o <org>
delete [SELECT Id FROM Opportunity WHERE Event__c != null];
delete [SELECT Id FROM Product2 WHERE Start_Date__c != null];
delete [SELECT Id FROM Pricebook2 WHERE Name = 'Event Tickets'];
delete [SELECT Id FROM Lead WHERE Email LIKE '%@demo.example.com'];
delete [SELECT Id FROM Contact WHERE Email LIKE '%@demo.example.com'];
delete [SELECT Id FROM Account WHERE Name IN (
    'BlueOrbit Systems', 'Greenfield University', 'Apex Learning Hub', 'Lakeside College of Commerce',
    'Nimbus Cloud Partners', 'Quantum Retail', 'Orbit Health', 'Vertex Finance', 'Kite Analytics', 'Maple Logistics')];
System.debug('WIPE events=' + [SELECT COUNT() FROM Product2 WHERE Start_Date__c != null]
    + ' bookings=' + [SELECT COUNT() FROM Opportunity WHERE Event__c != null]
    + ' demoContacts=' + [SELECT COUNT() FROM Contact WHERE Email LIKE '%@demo.example.com']
    + ' demoLeads=' + [SELECT COUNT() FROM Lead WHERE Email LIKE '%@demo.example.com']);
