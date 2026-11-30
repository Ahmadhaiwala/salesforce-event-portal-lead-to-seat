trigger VenueSectionTrigger on Venue_Section__c (before insert, before update, after insert) {
    if (Trigger.isBefore && Trigger.isInsert) {
        VenueSectionHandler.beforeInsert(Trigger.new);
    } else if (Trigger.isBefore && Trigger.isUpdate) {
        VenueSectionHandler.beforeUpdate(Trigger.new, Trigger.oldMap);
    } else if (Trigger.isAfter && Trigger.isInsert) {
        VenueSectionHandler.afterInsert(Trigger.new);
    }
}
