// Creates 10 companies and 80 people (all @demo.example.com, so they are easy to find and remove).
// Does nothing if the demo people already exist.
// Run with: sf apex run -f scripts/apex/demo/1-people.apex -o <org>
if ([SELECT COUNT() FROM Contact WHERE Email LIKE '%@demo.example.com'] > 0) {
    System.debug('D1 demo people already exist, nothing to do');
} else {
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
    System.debug('D1 accounts=' + [SELECT COUNT() FROM Account] + ' contacts=' + [SELECT COUNT() FROM Contact WHERE Email LIKE '%@demo.example.com']);
}
