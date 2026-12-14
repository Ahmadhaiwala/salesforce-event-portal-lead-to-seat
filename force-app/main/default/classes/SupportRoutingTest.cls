/**
 * Tests that a customer's case lands in the right support queue, and that an escalated case shows as Escalated.
 */
@IsTest
private class SupportRoutingTest {

    private static Id queueId(String developerName) {
        return [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = :developerName].Id;
    }

    private static Case make(String topic) {
        SupportCaseService.CaseInput i = new SupportCaseService.CaseInput();
        i.email = 'r' + Math.abs(topic.hashCode()) + '@help.test'; // one address per topic: the daily cap is 5 per address
        i.topic = topic;
        i.message = 'Testing where this lands: ' + topic;
        SupportCaseService.CaseResult res = SupportCaseService.createCase(i, null);
        return [SELECT OwnerId, Priority, Status, IsEscalated FROM Case WHERE CaseNumber = :res.caseNumber];
    }

    @IsTest
    static void everyTopicGoesToItsTeamQueue() {
        Map<String, String> expected = new Map<String, String>{
            'Payment' => 'Payments_Support',
            'Booking change' => 'Bookings_Support',
            'Seat' => 'Bookings_Support',
            'Login' => 'Technical_Support',
            'Website problem' => 'Technical_Support',
            'Event question' => 'General_Support',
            'Other' => 'General_Support'
        };
        for (String topic : expected.keySet()) {
            Assert.areEqual(queueId(expected.get(topic)), make(topic).OwnerId, topic + ' should go to ' + expected.get(topic));
        }
    }

    @IsTest
    static void aWebsiteProblemIsMediumPriority() {
        Assert.areEqual('Medium', make('Website problem').Priority);
    }

    @IsTest
    static void aCaseHandedToTheEscalatedQueueShowsAsEscalated() {
        Case c = make('Payment');
        c.IsEscalated = true;
        c.OwnerId = queueId('Escalated_Cases');
        update c;
        Case after = [SELECT Status, IsEscalated FROM Case WHERE Id = :c.Id];
        Assert.areEqual('Escalated', after.Status);
        Assert.isTrue(after.IsEscalated);
    }

    @IsTest
    static void aFirstAlertDoesNotChangeTheStatus() {
        Case c = make('Seat');
        c.IsEscalated = true;
        update c;
        Assert.areEqual('New', [SELECT Status FROM Case WHERE Id = :c.Id].Status, 'still with its own team');
    }

    @IsTest
    static void aClosedCaseIsLeftAlone() {
        Case c = make('Other');
        c.Status = 'Closed';
        update c;
        c = [SELECT Id, OwnerId FROM Case WHERE Id = :c.Id];
        c.IsEscalated = true;
        c.OwnerId = queueId('Escalated_Cases');
        update c;
        Assert.areEqual('Closed', [SELECT Status FROM Case WHERE Id = :c.Id].Status);
    }
}
