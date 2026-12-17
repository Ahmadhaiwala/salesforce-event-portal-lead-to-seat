// An email an agent sent to the customer from a case completes the case's First Response timer. See CaseSla.
trigger EmailMessageSla on EmailMessage (after insert) {
    CaseSla.afterEmailsSent(Trigger.new);
}
