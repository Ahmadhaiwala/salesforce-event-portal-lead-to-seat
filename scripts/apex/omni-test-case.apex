// Creates one clearly-marked test case; the assignment rule sends it to the Payments queue.
Database.DMLOptions opts = new Database.DMLOptions();
opts.assignmentRuleHeader.useDefaultRule = true;
Case c = new Case(Subject = '[TEST] Omni-Channel routing check (Payment)', Description = 'Safe to close.',
    Origin = 'Web', Priority = 'High', Topic__c = 'Payment', SuppliedEmail = 'omni-check@example.com');
c.setOptions(opts);
insert c;
System.debug('created ' + c.Id);
