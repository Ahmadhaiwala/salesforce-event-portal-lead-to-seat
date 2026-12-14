// Grants the new Online presence status to the support permission set and the two agent profiles.
Id st = [SELECT Id FROM ServicePresenceStatus WHERE DeveloperName = 'Support_Online'].Id;
List<SetupEntityAccess> add = new List<SetupEntityAccess>();
for (PermissionSet p : [SELECT Id FROM PermissionSet WHERE Name = 'Support_Agent_Access' OR (IsOwnedByProfile = true AND Profile.Name IN ('Event Organizer', 'Event Approver'))]) {
    add.add(new SetupEntityAccess(ParentId = p.Id, SetupEntityId = st));
}
insert add;
System.debug('granted ' + add.size());
