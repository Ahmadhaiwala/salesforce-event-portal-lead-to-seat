Id ps = [SELECT Id FROM PermissionSet WHERE Name = 'Support_Agent_Access' LIMIT 1].Id;
delete [SELECT Id FROM SetupEntityAccess WHERE ParentId = :ps AND SetupEntityType = 'ServicePresenceStatus'];
List<SetupEntityAccess> sea = new List<SetupEntityAccess>();
for (ServicePresenceStatus st : [SELECT Id FROM ServicePresenceStatus WHERE DeveloperName IN ('Support_Available', 'Support_Busy')]) {
    sea.add(new SetupEntityAccess(ParentId = ps, SetupEntityId = st.Id));
}
insert sea;
System.debug('re-granted ' + sea.size());
