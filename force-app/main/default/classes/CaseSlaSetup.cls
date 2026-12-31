/**
 * One-time setup for support deadlines (see CaseSla): creates the "Event Support" entitlement that gives every support
 * case its timers, and gives the cases that are already open the same timers. Safe to run again.
 * Run: sf apex run --file scripts/apex/seed-entitlement.apex
 * It is a class (not a loose script) because the Case entitlement fields are only visible to Service Cloud users
 * while a class runs with the system's view.
 */
public without sharing class CaseSlaSetup {

    public static String run() {
        Account acct;
        List<Account> accts = [SELECT Id FROM Account WHERE Name = 'Event Support Customers' LIMIT 1];
        if (accts.isEmpty()) {
            acct = new Account(Name = 'Event Support Customers');
            insert acct;
        } else {
            acct = accts[0];
        }
        Id entitlementId;
        List<Entitlement> have = [SELECT Id FROM Entitlement WHERE Name = :CaseSla.DEFAULT_ENTITLEMENT LIMIT 1];
        if (have.isEmpty()) {
            SlaProcess process = [SELECT Id FROM SlaProcess WHERE Name = 'Event_Support_SLA' LIMIT 1];
            BusinessHours hours = [SELECT Id FROM BusinessHours WHERE Name = 'Support Hours' LIMIT 1];
            Entitlement e = new Entitlement(Name = CaseSla.DEFAULT_ENTITLEMENT, AccountId = acct.Id,
                SlaProcessId = process.Id, BusinessHoursId = hours.Id, StartDate = Date.today());
            insert e;
            entitlementId = e.Id;
        } else {
            entitlementId = have[0].Id;
        }
        List<Case> open = [SELECT Id FROM Case WHERE IsClosed = false AND EntitlementId = null];
        for (Case c : open) {
            c.EntitlementId = entitlementId;
        }
        update open;
        return 'Entitlement ' + entitlementId + '; ' + open.size() + ' open cases now have timers.';
    }
}
