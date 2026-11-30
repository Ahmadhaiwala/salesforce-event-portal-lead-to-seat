// ---- venues (sections only matter to organizers; visitors see one hall of rows A, B, C...) ----
List<Venue__c> venues = new List<Venue__c>{
    new Venue__c(Name = 'Grand Hall', City__c = 'Bengaluru', Address__c = 'MG Road'),
    new Venue__c(Name = 'Summit Arena', City__c = 'Mumbai', Address__c = 'BKC'),
    new Venue__c(Name = 'Innovation Lab', City__c = 'Pune', Address__c = 'Hinjewadi'),
    new Venue__c(Name = 'Studio Room', City__c = 'Bengaluru', Address__c = 'Indiranagar'),
    new Venue__c(Name = 'Workshop Loft', City__c = 'Hyderabad', Address__c = 'HITEC City')
};
insert venues;
Map<String, Id> v = new Map<String, Id>();
for (Venue__c x : venues) { v.put(x.Name, x.Id); }
insert new List<Venue_Section__c>{
    new Venue_Section__c(Name = 'Front', Venue__c = v.get('Grand Hall'), Rows__c = 3, Seats_Per_Row__c = 8, Sort_Order__c = 1),
    new Venue_Section__c(Name = 'Back', Venue__c = v.get('Grand Hall'), Rows__c = 5, Seats_Per_Row__c = 10, Sort_Order__c = 2),
    new Venue_Section__c(Name = 'Main floor', Venue__c = v.get('Summit Arena'), Rows__c = 10, Seats_Per_Row__c = 14, Sort_Order__c = 1),
    new Venue_Section__c(Name = 'Balcony', Venue__c = v.get('Summit Arena'), Rows__c = 4, Seats_Per_Row__c = 14, Sort_Order__c = 2),
    new Venue_Section__c(Name = 'Lab', Venue__c = v.get('Innovation Lab'), Rows__c = 4, Seats_Per_Row__c = 8, Sort_Order__c = 1),
    new Venue_Section__c(Name = 'Studio', Venue__c = v.get('Studio Room'), Rows__c = 3, Seats_Per_Row__c = 6, Sort_Order__c = 1),
    new Venue_Section__c(Name = 'Loft', Venue__c = v.get('Workshop Loft'), Rows__c = 5, Seats_Per_Row__c = 10, Sort_Order__c = 1)
};

// ---- companies and people (all @demo.example.com, so they are easy to find and remove) ----
List<String> companies = new List<String>{ 'BlueOrbit Systems', 'Greenfield University', 'Apex Learning Hub', 'Lakeside College of Commerce',
    'Nimbus Cloud Partners', 'Quantum Retail', 'Orbit Health', 'Vertex Finance', 'Kite Analytics', 'Maple Logistics' };
List<Account> accs = new List<Account>();
for (String c : companies) { accs.add(new Account(Name = c)); }
insert accs;

List<String> first = new List<String>{ 'Aarav','Vivaan','Aditya','Arjun','Rohan','Karan','Neel','Yash','Dev','Kabir','Ishaan','Reyansh','Aman','Rahul','Vikram',
    'Ananya','Diya','Isha','Kavya','Meera','Nisha','Priya','Riya','Saanvi','Tara','Zoya','Aisha','Pooja','Sneha','Divya' };
List<String> last = new List<String>{ 'Sharma','Patel','Mehta','Reddy','Iyer','Nair','Gupta','Joshi','Singh','Khan','Verma','Shah','Desai','Kulkarni','Bose' };
List<String> jobs = new List<String>{ 'Software Developer','Salesforce Developer','Salesforce Admin','Business Analyst','Data Analyst / Scientist','QA / Test Engineer','Project / Product Manager','Team Lead / Manager','Consultant','Freelancer' };
List<String> quals = new List<String>{ 'B.Tech / B.E.','BCA','B.Sc','MCA','MBA','M.Tech / M.E.','B.Com','Diploma' };
List<Contact> people = new List<Contact>();
for (Integer i = 0; i < 80; i++) {
    String f = first.get(Math.mod(i * 7, first.size()));
    String l = last.get(Math.mod(i * 4 + (i / 30), last.size()));
    people.add(new Contact(
        FirstName = f, LastName = l,
        Email = (f + '.' + l + (i + 1)).toLowerCase() + '@demo.example.com',
        AccountId = accs.get(Math.mod(i, accs.size())).Id,
        Title = jobs.get(Math.mod(i * 3, jobs.size())),
        Qualification__c = quals.get(Math.mod(i * 5, quals.size())),
        Years_of_Experience__c = Math.mod(i * 7, 14) + 1,
        Phone = '+91 98' + String.valueOf(10000000 + i * 7919).left(8)
    ));
}
insert people;
System.debug('D1 venues=' + [SELECT COUNT() FROM Venue__c] + ' seats=' + [SELECT COUNT() FROM Seat__c] + ' accounts=' + [SELECT COUNT() FROM Account] + ' contacts=' + [SELECT COUNT() FROM Contact]);
