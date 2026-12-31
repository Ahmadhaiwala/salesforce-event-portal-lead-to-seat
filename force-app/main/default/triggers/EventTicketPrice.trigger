trigger EventTicketPrice on Product2 (after insert, after update) {
    EventTicketPriceSync.sync(Trigger.new, Trigger.oldMap);
}
