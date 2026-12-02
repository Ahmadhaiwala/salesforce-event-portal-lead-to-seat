Removing the seat objects from an org that already has them (deleting files from git does NOT delete them from the org).
Run in this order:
1. Deploy force-app (adds Venue.Max_Seats__c; the new code no longer uses seats):
     sf project deploy start -d force-app -o <org>
2. Copy each venue's old seat total into Max Seats (needs Total_Seats__c, so do it BEFORE step 3):
     sf apex run -f scripts/apex/migrateVenueMaxSeats.apex -o <org>
3. Delete the seat objects, fields, trigger and classes:
     sf project deploy start --manifest destructive/package.xml --post-destructive-changes destructive/destructiveChanges.xml -o <org>
   If Salesforce refuses because the objects reference each other, delete Registration_Seat__c first, then Seat__c, then Venue_Section__c (Setup > Object Manager).
Held seats and seat labels on old bookings are lost; seat counts on registrations and events are kept.
