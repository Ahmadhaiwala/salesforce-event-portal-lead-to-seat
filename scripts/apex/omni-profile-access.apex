// Also grant the presence statuses on the agents' profiles (not only via the permission set).
List<SetupEntityAccess> add = new List<SetupEntityAccess>();
for (PermissionSet p : [SELECT Id FROM PermissionSet WHERE IsOwnedByProfile = true AND Profile.Name IN ('Event Organizer', 'Event Approver')]) {
    for (ServicePresenceStatus s : [SELECT Id FROM ServicePresenceStatus WHERE DeveloperName IN ('Support_Available', 'Support_Busy')]) {
        add.add(new SetupEntityAccess(ParentId = p.Id, SetupEntityId = s.Id));
    }
}
insert add;
System.debug('profile grants ' + add.size());
