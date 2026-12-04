@IsTest
private class EventControllerTest {
    @TestSetup
    static void setup() {
        insert new List<Product2>{
            new Product2(Name = 'Soon Open', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 5, Status__c = 'Open', Allow_Special_Requests__c = false),
            new Product2(Name = 'Soon Special', IsActive = true, Start_Date__c = Datetime.now().addDays(12), Max_Seats__c = 5, Status__c = 'Open', Allow_Special_Requests__c = true),
            new Product2(Name = 'Closed', IsActive = true, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 5, Status__c = 'Closed'),
            new Product2(Name = 'Past', IsActive = true, Start_Date__c = Datetime.now().addDays(-5), Max_Seats__c = 5, Status__c = 'Open'),
            new Product2(Name = 'Far', IsActive = true, Start_Date__c = Datetime.now().addMonths(6), Max_Seats__c = 5, Status__c = 'Open'),
            new Product2(Name = 'Inactive', IsActive = false, Start_Date__c = Datetime.now().addDays(10), Max_Seats__c = 5, Status__c = 'Open')
        };
    }

    @IsTest
    static void returnsOnlyActiveOpenUpcomingWithinFourMonths() {
        List<EventController.EventOption> opts = EventController.getOpenEvents(null);
        Set<String> names = new Set<String>();
        for (EventController.EventOption o : opts) {
            names.add(o.name);
        }
        Assert.isTrue(names.contains('Soon Open'));
        Assert.isTrue(names.contains('Soon Special'));
        Assert.isFalse(names.contains('Closed'));
        Assert.isFalse(names.contains('Past'));
        Assert.isFalse(names.contains('Far'));
        Assert.isFalse(names.contains('Inactive'));
    }

    @IsTest
    static void newEventsStartWithAllSeatsFree() {
        Boolean found = false;
        for (EventController.EventOption o : EventController.getOpenEvents(null)) {
            if (o.name == 'Soon Open') {
                found = true;
                Assert.areEqual(5, o.seatsLeft);
                Assert.areEqual(5, o.maxSeats);
                Assert.areEqual('OPEN', o.state);
            }
        }
        Assert.isTrue(found);
    }

    @IsTest
    static void stateAndLabel() {
        EventController.EventOption openOpt = EventController.toOption(new Product2(Name = 'a', Remaining_Seats__c = 12));
        Assert.areEqual('OPEN', openOpt.state);
        Assert.areEqual('12 seats left', openOpt.label);
        Assert.areEqual('1 seat left', EventController.toOption(new Product2(Name = 'o', Remaining_Seats__c = 1)).label);
        Assert.areEqual(20, EventController.toOption(new Product2(Name = 'm', Max_Seats__c = 20, Remaining_Seats__c = 3)).maxSeats);
        EventController.EventOption req = EventController.toOption(new Product2(Name = 'b', Remaining_Seats__c = 0, Allow_Special_Requests__c = true));
        Assert.areEqual('REQUEST', req.state);
        Assert.areEqual('Full - request a spot', req.label);
        EventController.EventOption full = EventController.toOption(new Product2(Name = 'c', Remaining_Seats__c = null));
        Assert.areEqual('FULL', full.state);
        Assert.areEqual('Full', full.label);
    }

    @IsTest
    static void descriptionAndOnlyHttpsImagesArePassedOn() {
        EventController.EventOption o = EventController.toOption(new Product2(Name = 'd', Description = 'About it', Tagline__c = 'Hi', DisplayUrl = 'https://example.com/a.png'));
        Assert.areEqual('About it', o.description);
        Assert.areEqual('Hi', o.tagline);
        Assert.areEqual('https://example.com/a.png', o.imageUrl);
        Assert.isNull(EventController.toOption(new Product2(Name = 'e', DisplayUrl = 'http://example.com/a.png')).imageUrl, 'plain http is not passed on');
        Assert.isNull(EventController.toOption(new Product2(Name = 'f')).imageUrl);
    }
}
