Demo data for the Company org (2026-11-30). Run in order with: sf apex run -o <org> -f <file>
0 wipes ALL events, registrations, leads, contacts, accounts, opportunities, tasks, venues (careful).
1 creates 5 venues (370 seats in total, as a Max Seats number on each venue), 10 accounts, 80 contacts (@demo.example.com).
2 creates 16 events and ~109 bookings. Edit FROM_I and TO_I at the top and run it 4 times (0-2, 3-5, 6-8, 9-11, 12-15) to stay inside Apex limits.
3 adds interest-list leads and Closed Lost opportunities.
Bookings are inserted as Approved or Rejected (the status default is Confirmed, which would start the sit_engine flow and email the fake people) and then moved to Confirmed or Pending Approval by an update, so no emails go out and no approvals start.
