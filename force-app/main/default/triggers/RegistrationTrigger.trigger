/**
 * ONE trigger per object, no logic here - it hands off to RegistrationHandler.
 * Only "after update" is needed: seats for a Confirmed registration are taken by the
 * Seat_Engine flow on create; this trigger covers Pending Approval -> Approved.
 */
trigger RegistrationTrigger on Registration__c (after update) {
    if (Trigger.isAfter && Trigger.isUpdate) {
        RegistrationHandler.onAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}
