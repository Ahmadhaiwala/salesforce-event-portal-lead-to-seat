// Creates the "Event Support" entitlement that gives every support case its timers (first response and resolution),
// and gives the cases that are already open the same timers. Safe to run again.
// Run: sf apex run --file scripts/apex/seed-entitlement.apex
// Needs the Event_Support_SLA entitlement process and the Support Hours business hours (both are in force-app).
System.debug('SEED: ' + CaseSlaSetup.run());
