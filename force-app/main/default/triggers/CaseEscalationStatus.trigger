// When an escalation rule hands a case to the Escalated Cases queue, show it as Escalated.
// The first-level escalation only alerts the team, so it leaves the status alone.
trigger CaseEscalationStatus on Case (before update) {
    CaseEscalationHandler.markEscalated(Trigger.new, Trigger.oldMap);
}
