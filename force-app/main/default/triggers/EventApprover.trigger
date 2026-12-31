trigger EventApprover on Product2 (before insert, before update) {
    EventApproverRules.oneOpenEventEach(Trigger.new, Trigger.oldMap);
}
