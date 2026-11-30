/*
 * removeDemoData.apex  -  removes everything loadDemoData.apex created in the "Company" org.
 *
 * Run:  sf apex run --file scripts/apex/company-org/removeDemoData.apex -o <your-org-alias>
 *
 * Deletes ONLY: the 8 demo events (and with them their registrations, since Registration is a
 * master-detail child), Opportunities with Next Step = 'DEMO DATA', contacts whose email ends
 * in @demo.example.com, and accounts with Site = 'DEMO DATA'.
 * Your own events, registrations, contacts and opportunities are not touched.
 * Records stay in the Recycle Bin for 15 days.
 */
List<String> eventNames = new List<String>{
    'AI Masterclass', 'Cloud Expo Bangalore', 'Design Jam Live', 'Robotics 101',
    'Data Science Summit', 'Cloud Security Workshop', 'Salesforce Admin Day', 'Hackathon Night'
};
String likePattern = '%@demo.example.com';

delete [SELECT Id FROM Event__c WHERE Name IN :eventNames];
delete [SELECT Id FROM Opportunity WHERE NextStep = 'DEMO DATA'];
delete [SELECT Id FROM Lead WHERE Email LIKE :likePattern];   // open leads kept for demo contacts
delete [SELECT Id FROM Contact WHERE Email LIKE :likePattern];
delete [SELECT Id FROM Account WHERE Site = 'DEMO DATA'];
System.debug('Demo data removed.');
