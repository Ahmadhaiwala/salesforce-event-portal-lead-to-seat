trigger BookingApproverShare on Opportunity (before insert, before update, after insert, after update) {
    if (Trigger.isBefore) {
        EventApproverRules.fillBlankApprover(Trigger.new);
    } else {
        EventApproverRules.shareBookings(Trigger.new, Trigger.oldMap);
    }
}
