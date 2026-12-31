// Email to Case: shows the email address(es) that turn incoming emails into support cases.
// The Email Service "SupportInbound" (class SupportInboundEmail) is deployed from force-app. The address itself cannot be
// created by Apex (DML on EmailServicesAddress is not allowed), so create it ONE of these ways:
//   1. Setup > Email Services > SupportInbound > "New Email Address": Email Address Name "eventsupport", Context User = the
//      user the cases should be created as, Accept Email From = blank (anyone) > Save.
//   2. Metadata: add to emailservices/SupportInbound.xml, inside <EmailServicesFunction>:
//        <emailServicesAddresses>
//            <developerName>eventsupport</developerName><isActive>true</isActive><localPart>eventsupport</localPart>
//            <runAsUser>USERNAME OF THE CONTEXT USER</runAsUser>
//        </emailServicesAddresses>
//      and deploy (kept out of the repo file because the username belongs to one org).
// Run this script to print the address to give customers (or to forward your support Gmail to):
//   sf apex run --file scripts/apex/seed-email-to-case.apex
EmailServicesFunction fn = [SELECT Id FROM EmailServicesFunction WHERE FunctionName = 'SupportInbound' LIMIT 1];
Integer n = 0;
for (EmailServicesAddress a : [SELECT LocalPart, EmailDomainName, IsActive, RunAsUserId FROM EmailServicesAddress WHERE FunctionId = :fn.Id]) {
    System.debug('EMAIL TO CASE ADDRESS: ' + a.LocalPart + '@' + a.EmailDomainName + ' (active: ' + a.IsActive + ', runs as ' + a.RunAsUserId + ')');
    n++;
}
if (n == 0) {
    System.debug('EMAIL TO CASE ADDRESS: none yet. Create one (see the notes at the top of this file).');
}
