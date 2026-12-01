@IsTest
private class VenueSectionHandlerTest {

    @IsTest
    static void sectionGeneratesSeatsAndVenueTotal() {
        Venue__c v = new Venue__c(Name = 'Test Hall');
        insert v;
        insert new List<Venue_Section__c>{
            new Venue_Section__c(Name = 'Gold', Venue__c = v.Id, Rows__c = 2, Seats_Per_Row__c = 3, Sort_Order__c = 1),
            new Venue_Section__c(Name = 'Silver', Venue__c = v.Id, Rows__c = 1, Seats_Per_Row__c = 4, Sort_Order__c = 2)
        };
        Assert.areEqual(10, [SELECT COUNT() FROM Seat__c WHERE Venue__c = :v.Id]);
        Assert.areEqual(10, [SELECT Total_Seats__c FROM Venue__c WHERE Id = :v.Id].Total_Seats__c);
        Seat__c s = [SELECT Name, Row__c, Number__c FROM Seat__c WHERE Name = 'B-3'];
        Assert.areEqual('B', s.Row__c);
        // the second section carries on from row C: no clash with the first section's rows
        Assert.areEqual(4, [SELECT COUNT() FROM Seat__c WHERE Venue__c = :v.Id AND Row__c = 'C']);
        Assert.areEqual(3, s.Number__c);
    }

    @IsTest
    static void rowsCannotChangeAfterCreation() {
        Venue__c v = new Venue__c(Name = 'Test Hall 2');
        insert v;
        Venue_Section__c sec = new Venue_Section__c(Name = 'A', Venue__c = v.Id, Rows__c = 1, Seats_Per_Row__c = 2);
        insert sec;
        sec.Rows__c = 2;
        Database.SaveResult r = Database.update(sec, false);
        Assert.isFalse(r.isSuccess());
        sec.Rows__c = 1;
        sec.Name = 'A renamed';
        Assert.isTrue(Database.update(sec, false).isSuccess(), 'renaming is allowed');
    }

    @IsTest
    static void outOfRangeIsRejected() {
        Venue__c v = new Venue__c(Name = 'Test Hall 3');
        insert v;
        Database.SaveResult r = Database.insert(new Venue_Section__c(Name = 'Big', Venue__c = v.Id, Rows__c = 27, Seats_Per_Row__c = 10), false);
        Assert.isFalse(r.isSuccess());
    }

    @IsTest
    static void aVenueCannotHaveMoreThan26RowsInTotal() {
        Venue__c v = new Venue__c(Name = 'Tall Hall');
        insert v;
        insert new Venue_Section__c(Name = 'One', Venue__c = v.Id, Rows__c = 20, Seats_Per_Row__c = 2);
        Database.SaveResult r = Database.insert(new Venue_Section__c(Name = 'Two', Venue__c = v.Id, Rows__c = 7, Seats_Per_Row__c = 2), false);
        Assert.isFalse(r.isSuccess(), '20 + 7 rows is more than the 26 letters');
    }
}
