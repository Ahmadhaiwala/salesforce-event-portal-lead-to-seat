// One-off: copy each venue's old roll-up total (sum of its sections) into the new Max Seats field.
// Run after deploying Venue__c.Max_Seats__c and BEFORE deleting Venue__c.Total_Seats__c.
List<Venue__c> venues = [SELECT Id, Total_Seats__c FROM Venue__c WHERE Max_Seats__c = null];
for (Venue__c v : venues) { v.Max_Seats__c = v.Total_Seats__c; }
update venues;
System.debug('Venues updated: ' + venues.size());
