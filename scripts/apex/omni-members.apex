// Demo staffing for Omni-Channel: put the two demo agents straight into the queues they work,
// and give the support permission set access to the presence statuses.
Map<String, Id> q = new Map<String, Id>();
for (Group g : [SELECT Id, DeveloperName FROM Group WHERE Type = 'Queue']) { q.put(g.DeveloperName, g.Id); }
Id organizer = [SELECT Id FROM User WHERE Name = 'Demo Event Organizer' LIMIT 1].Id;
Id approver = [SELECT Id FROM User WHERE Name = 'Demo Event Approver' LIMIT 1].Id;
Map<String, Id> wanted = new Map<String, Id>{
    'Payments_Support' => organizer, 'Bookings_Support' => organizer,
    'Technical_Support' => approver, 'General_Support' => approver
};
Set<String> have = new Set<String>();
for (GroupMember m : [SELECT GroupId, UserOrGroupId FROM GroupMember WHERE GroupId IN :q.values()]) {
    have.add(m.GroupId + ':' + m.UserOrGroupId);
}
List<GroupMember> add = new List<GroupMember>();
for (String name : wanted.keySet()) {
    if (!have.contains(q.get(name) + ':' + wanted.get(name))) {
        add.add(new GroupMember(GroupId = q.get(name), UserOrGroupId = wanted.get(name)));
    }
}
insert add;
Id ps = [SELECT Id FROM PermissionSet WHERE Name = 'Support_Agent_Access' LIMIT 1].Id;
Set<Id> existing = new Set<Id>();
for (SetupEntityAccess s : [SELECT SetupEntityId FROM SetupEntityAccess WHERE ParentId = :ps]) { existing.add(s.SetupEntityId); }
List<SetupEntityAccess> sea = new List<SetupEntityAccess>();
for (ServicePresenceStatus st : [SELECT Id FROM ServicePresenceStatus WHERE DeveloperName IN ('Support_Available', 'Support_Busy')]) {
    if (!existing.contains(st.Id)) { sea.add(new SetupEntityAccess(ParentId = ps, SetupEntityId = st.Id)); }
}
insert sea;
System.debug('members added ' + add.size() + ', presence access added ' + sea.size());
