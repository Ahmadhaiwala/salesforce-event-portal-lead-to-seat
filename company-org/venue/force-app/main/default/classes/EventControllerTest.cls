@IsTest
private class EventControllerTest {
    @TestSetup
    static void setup() {
        insert new List<Event__c>{
            new Event__c(Name = 'Soon Open', Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 5, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Event__c(Name = 'Soon Special', Start_Date__c = Datetime.now().addDays(12), Max_Seats__c = 5, Status__c = 'Open', Allow_Special_Requests__c = true),
            new Event__c(Name = 'Closed', Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 5, Status__c = 'Closed'),
            new Event__c(Name = 'Past', Start_Date__c = Datetime.now().addDays(-5), Max_Seats__c = 5, Status__c = 'Open'),
            new Event__c(Name = 'Far', Start_Date__c = Datetime.now().addMonths(6), Max_Seats__c = 5, Status__c = 'Open')
        };
    }

    @IsTest
    static void returnsOnlyOpenUpcomingWithinFourMonths() {
        List<EventController.EventOption> opts = EventController.getOpenEvents();
        Set<String> names = new Set<String>();
        for (EventController.EventOption o : opts) {
            names.add(o.name);
        }
        Assert.isTrue(names.contains('Soon Open'));
        Assert.isTrue(names.contains('Soon Special'));
        Assert.isFalse(names.contains('Closed'));
        Assert.isFalse(names.contains('Past'));
        Assert.isFalse(names.contains('Far'));
    }

    @IsTest
    static void stateAndLabel() {
        EventController.EventOption openOpt = EventController.toOption(new Event__c(Name = 'a', Remaining_Seats__c = 12));
        Assert.areEqual('OPEN', openOpt.state);
        Assert.areEqual('12 seats left', openOpt.label);
        Assert.areEqual(20, EventController.toOption(new Event__c(Name = 'm', Max_Seats__c = 20, Remaining_Seats__c = 3)).maxSeats);
        EventController.EventOption req = EventController.toOption(new Event__c(Name = 'b', Remaining_Seats__c = 0, Allow_Special_Requests__c = true));
        Assert.areEqual('REQUEST', req.state);
        Assert.areEqual('Full - request a spot', req.label);
        EventController.EventOption full = EventController.toOption(new Event__c(Name = 'c', Remaining_Seats__c = null));
        Assert.areEqual('FULL', full.state);
        Assert.areEqual('Full', full.label);
    }
}