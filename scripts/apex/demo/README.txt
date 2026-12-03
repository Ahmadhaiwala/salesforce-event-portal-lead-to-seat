Demo data for the event portal. Run in order with: sf apex run -f <file> -o <org>

0-wipe-demo-data.apex       removes only the demo data (event bookings, demo events, @demo.example.com people, leads and companies)
1-people.apex               10 companies and 80 people (@demo.example.com). Skips if they already exist.
2-events-and-bookings.apex  16 events (Product2) and about 110 bookings (Opportunity), including pending requests sent to the approval process
3-interest-list.apex        interest-list entries (leads and Interest List opportunities) for the two full events that take no special requests
4-prices-and-quotes.apex    the "Event Tickets" price book with a dummy ticket price for each event (one is free), plus a ticket line and a Quote on every confirmed, approved and pending booking. Safe to run again.

Run 0 first to reload from scratch. Bookings are created without their event first and the event is attached afterwards,
so the seat flows do not take seats or send emails during the load. The seats left on each event are then set directly.
Needs the Event Request Approval process and the Opportunity and Product2 flows to be deployed.
