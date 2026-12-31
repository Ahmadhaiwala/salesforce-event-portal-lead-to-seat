// Support deadlines: gives new cases the default entitlement (which starts the timers), stops the clock while a case
// waits on the customer, and completes the Resolve Case timer when a case is closed. See CaseSla.
trigger CaseSlaTrigger on Case (before insert, before update, after update) {
    if (Trigger.isBefore) {
        CaseSla.prepare(Trigger.new);
    } else {
        CaseSla.afterCasesUpdated(Trigger.new, Trigger.oldMap);
    }
}
