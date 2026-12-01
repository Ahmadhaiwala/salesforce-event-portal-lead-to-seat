/*
 * removeDemoData.apex - deletes everything loadDemoData.apex created.
 *
 * Run:  sf apex run --file scripts/apex/removeDemoData.apex -o vscodeOrg
 *
 * Deletes: the 8 demo events (and, with them, ALL their registrations - the Registration is a
 * master-detail child), the demo Opportunities (Next Step = 'DEMO DATA'), the demo contacts
 * (email ends in @demo.example.com) and the demo accounts (Site = 'DEMO DATA').
 * Records go to the Recycle Bin for 15 days.
 */
List<String> eventNames = new List<String>{
    'AI Bootcamp', 'Cloud Expo', 'Design Jam', 'Robotics 101', 'Data Science Summit',
    'Cloud Security Workshop', 'Salesforce Admin Day', 'Hackathon Night'
};
String likePattern = '%@demo.example.com';

delete [SELECT Id FROM Event__c WHERE Name IN :eventNames];
delete [SELECT Id FROM Opportunity WHERE NextStep = 'DEMO DATA'];
delete [SELECT Id FROM Contact WHERE Email LIKE :likePattern];
delete [SELECT Id FROM Account WHERE Site = 'DEMO DATA'];
System.debug('Demo data removed.');
