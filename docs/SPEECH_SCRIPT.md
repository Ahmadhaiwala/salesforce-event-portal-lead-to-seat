# Event Registration Portal: 10-minute speech and demo script

Use this with the deck **Event Registration Portal - Overview (non-technical).pptx**. About **5 minutes of talking**, then about **4.5 minutes of live demo**, then a short close.

Read the lines marked **SAY** out loud, in your own words. Lines marked **DO** are what you click. Speak slowly: this script is about 1,000 words of speech. At a calm 130 words a minute that is about 7.5 minutes, and the clicking, pauses and waiting during the demo fill the rest of the 10 minutes.

## The timeline

| Time | What | On screen |
|---|---|---|
| 0:00 to 0:40 | Introduction | Slide 1 |
| 0:40 to 1:35 | The problem | Slide 2 |
| 1:35 to 2:30 | What a visitor sees | Slide 3 |
| 2:30 to 3:35 | What happens behind the scenes | Slide 4 |
| 3:35 to 4:25 | Who uses it | Slide 5 |
| 4:25 to 4:40 | Hand over to the demo | Slide 5, then switch |
| 4:40 to 9:20 | **Live demo** (5 steps) | Browser |
| 9:20 to 10:00 | Close | Slide 6 |

---

## Before you start (do this 15 minutes earlier)

1. **Open four windows or tabs and keep them ready:**
   - **A.** The public website (your site address ends in `/vforcesite`). Open it a minute early, because it loads slowest the first time.
   - **B.** Salesforce as admin, in the Event Registration app.
   - **C.** A second browser or a private window, already signed in **as Demo Event Approver** (Setup → Users → Login). Do it in the private window so it doesn't sign out your admin tab.
   - **D.** Your email inbox.
2. **Use two email addresses** that have never booked these events (your own, or Gmail "plus" addresses such as `you+a@gmail.com` and `you+b@gmail.com`). If you reuse one, the site says "already registered".
3. **Don't use Cloud Security Workshop for rehearsal.** It has only **2 seats left**; the demo uses 1. Rehearse on **Hackathon Night** (26 left) or **Data Science Meetup** (38 left). If Cloud Security Workshop runs out, use Data Science Meetup in the demo.
4. **For the "full event" step use AI Masterclass.** It is full and accepts special requests. (Cloud Expo Bangalore is full and doesn't, which is useful to point at.)
5. **Open the Event Demand Dashboard once and click Refresh**, so it loads instantly later.
6. **Check your email arrives** from "Event Team". If it lands in spam, mark it "not spam" now.
7. **Slide 6 numbers** (15 events, 314 bookings, 17 follow-ups) are a snapshot. Today the org has 316 bookings and 16 open leads, and your demo adds more. In the speech, say "over 300 bookings" and "about 15 people to follow up".
8. **Take two screenshots as a backup:** the "You're booked!" screen and the dashboard.

---

## Part 1: The talk (about 5 minutes)

### Slide 1: Introduction (0:00 to 0:40)

**SAY:**
"Good morning everyone. My name is Ahmad Haiwala, and today I'm going to show you my project, the **Event Registration Portal**, which I built on Salesforce.

In one sentence: it lets anyone **book a seat at an event online**, and then the system takes care of everything else. It counts the seats, asks for approval when it's needed, sends the emails, and shows the results.

I'll spend about five minutes explaining how it works, and then I'll show it to you **live**."

*(Pause. Click to the next slide.)*

### Slide 2: The problem (0:40 to 1:35)

**SAY:**
"Let me start with the problem. Imagine a company that runs workshops and bootcamps, and every event has a **limited number of seats**. Say a workshop has sixty seats, and seventy people want to come. Somebody has to keep count, say yes to sixty people, and say no politely to ten. Doing that by hand causes four problems.

**One, double bookings.** Two people can be promised the very same last seat.

**Two, special requests.** When an event is full, an important guest may still want to come, and someone has to decide.

**Three, lost interest.** The people who wanted a seat but missed out are simply forgotten, even though they're exactly the people you'd want to invite next time.

**And four, emails.** Every confirmation and every reminder has to be sent by someone.

My goal was simple: let people **book on their own**, and let the system handle the rest."

### Slide 3: What a visitor sees (1:35 to 2:30)

**SAY:**
"This is what a visitor sees, and it takes about a minute. They open the website: **no account, no login**. They fill in their details. They choose an event, and they can see how many seats are left. Then they press **Submit**, and they get an answer straight away.

And the answer is always one of **three**.

If there is a seat, they see **'You're booked'**, and a confirmation email arrives.

If the event is full but accepts special requests, they see **'Request sent'**, and a person will decide.

And if the event is full and doesn't accept requests, they're asked to pick another event. But we still **keep their details**, so we can contact them later.

Notice that there is **no dead end**: whatever happens, the visitor always gets a clear answer, and we always keep the person."

### Slide 4: Behind the scenes (2:30 to 3:35)

**SAY:**
"So what happens after Submit? Here is the important part: **nobody has to do anything by hand**.

The system **counts the seat**, and it never sells more seats than the room holds, even if two people book at the same moment.

It **saves the person once**, so nobody is listed twice.

It **sends the emails**: a confirmation, the decision on a special request, and a reminder the day before the event.

When an event is full and someone asks for a spot, it **asks for approval**: the event owner or an approver decides.

And it keeps a **follow-up list**, so the people who didn't get a seat are never lost.

On the right, you can see the idea: three seats left, someone books, and the number drops to two, **instantly and automatically**.

In short: the person who books doesn't wait for anyone, and the organizer doesn't have to chase anyone."

### Slide 5: Who uses it (3:35 to 4:25)

**SAY:**
"Three kinds of people use the system, and each one sees **only what they need**.

The **attendee** just books a seat.

The **organizer** runs the events: creates and edits them, changes seat numbers, follows up with leads, and looks at the reports.

And the **approver** decides special requests for **any** event. They can look at events and bookings, but they **cannot change or delete anything**.

That keeps the data safe and every screen simple. The approver is limited on purpose: the person who decides shouldn't be able to quietly edit the numbers. And you'll see all three of these views in the demo."

### Hand over to the demo (4:25 to 4:40)

**SAY:**
"That was the idea. Now let me show you the real thing."

**DO:** switch to window **A** (the public website).

---

## Part 2: The live demo (about 4.5 minutes)

### Step 1: Book a seat (4:40 to 5:50)

**DO:** show the public site's event cards. Point at them.

**SAY:**
"This is the public website. No login. These are the upcoming events, and each card tells me how many seats are left. **Cloud Security Workshop has two seats left.** This one, Cloud Expo Bangalore, is full, so I can't even select it. And this one, **AI Masterclass, is full, but it says 'request a spot'**, so I could ask. I'll come back to that."

**DO:** fill the details (name, email A, a few words about your work) → **Next** → **Next** → choose **Cloud Security Workshop** → **Submit**.

**SAY (while typing):**
"I'll fill in my name, my email, and a few words about my work. Then I choose the event, and press Submit."

**EXPECT:** the screen says **"You're booked!"** with a registration number.

**SAY:**
"There it is: **you're booked.** The whole thing took less than a minute."

### Step 2: What the system did on its own (5:50 to 6:50)

**DO:** switch to window **B**. Open **Events** → **Cloud Security Workshop**.

**SAY:**
"Now let me show you what the system did **by itself**. Here is the event. The seats left went **down by one**, and I didn't touch it."

**DO:** open **Registrations** → the **All Registrations** list → the newest one (click the column to sort, or search for your name).

**SAY:**
"In Registrations, there's my new booking, with the status **Confirmed**. And the sales record attached to it is marked **Won**."

**DO:** switch to window **D** (inbox) and open the email.

**SAY:**
"And in my inbox, the **confirmation email**, sent automatically from 'Event Team'."

### Step 3: A full event and a special request (6:50 to 7:50)

**DO:** back to window **A**. Reload. Choose **AI Masterclass**.

**SAY:**
"Now the interesting case: a **full** event. AI Masterclass has no seats left, but it accepts special requests, so I'll ask for a spot."

**DO:** fill the details with **email B** → pick **AI Masterclass** → **Submit**.

**EXPECT:** the screen says the request was received ("we will check your special request").

**SAY:**
"The answer isn't 'booked', it's **'request sent'**. A person will decide."

**DO:** window **B** → **Registrations** → open the newest. Then **Leads** → switch the list to **All Open Leads**.

**SAY:**
"In Salesforce, this booking is **Pending Approval**, and **no seat was taken**. And look at Leads: this person is now on the **follow-up list**, so even before anyone decides, we haven't lost them."

### Step 4: The approver decides (7:50 to 8:50)

**DO:** switch to window **C** (the approver's window). Refresh.

**SAY:**
"Now I'm the **approver**. Look at the menu: only **Events, Registrations** and the booking form. Nothing else. I can open any booking, but I can't change it."

**DO:** **Registrations** → open the pending request (the newest one for AI Masterclass) → scroll to **Approval History** → click **Approve** → add a short comment → confirm.

**SAY:**
"I open the request, and I **approve** it. And now the rest happens automatically: the seat is taken, the deal is marked won, the guest gets an email, and the follow-up is closed."

**DO (optional, if time allows):** refresh the registration to show the status **Approved**.

### Step 5: The dashboard (8:50 to 9:20)

**DO:** window **B** → **Dashboards** → **Event Demand Dashboard** → click **Refresh**.

**SAY:**
"And for the organizer, **one screen**: how many events, how many bookings, the status of every registration, and the seats compared with the bookings. So demand is visible at a glance."

---

## Part 3: The close (9:20 to 10:00)

**DO:** switch back to the slides, **Slide 6**.

**SAY:**
"So to summarise. We have **fifteen events** and **over three hundred bookings**, and a list of people to follow up. The organizer sees demand at a glance.

Three benefits. **No overbooking**: every seat is counted, every time. **No lost interest**: everyone who wanted a seat is remembered. And **less manual work**: the emails and the approvals happen by themselves.

I built this on Salesforce using mostly clicks, and only a little code where it was really needed.

Thank you. I'm happy to take your questions."

---

## If something goes wrong

| Problem | What to do |
|---|---|
| The public site is slow or down | Use the backup screenshot of "You're booked!", and book from inside Salesforce instead: **Registration Wizard** tab in the app, same steps. |
| "You're already registered" | You reused an email. Use the other one, or a new "plus" address. |
| Cloud Security Workshop is out of seats | Use **Data Science Meetup** (38 left) for step 1 and say "this one has plenty of seats left". |
| The email is slow | Say "it's on its way" and move on; show it at the end. |
| The approver window isn't signed in | Skip the log-in step: approve as admin and say "the approver sees the same request, with fewer menus". |
| The dashboard is blank | Click **Refresh**, wait a few seconds; use the screenshot if it still fails. |
| You run out of time | Cut **Step 5** (dashboard) first, then the email check in **Step 2**. |
| You finish early | Show **Roles**: Setup → Users, or point at the three profiles on slide 5. |

## Tips for delivery

- **Pace:** about 130 words a minute. Pause after each of the three answers on slide 3, and after "instantly and automatically".
- **Don't read the slides.** Look at the audience; the slides are pictures to support you.
- **Say what you are about to click** before you click it, then say what it showed.
- **Keep one idea per slide.** If you lose your place, go back to the slide title and say it again.
- **The last line is your anchor:** "Thank you. I'm happy to take your questions."

## Three questions you may get right after the talk

**Q: Is it only for events?**
No. The same idea works for anything with limited places: classes, appointments, interviews, workshops.

**Q: What if two people book the last seat at the same moment?**
The system handles one booking at a time per event, so the second person simply sees that it's full. Nobody gets a seat that doesn't exist.

**Q: Could it send text messages or work on a phone?**
It works in a phone browser today. Text messages would be an addition, not a rebuild.

For deeper technical questions, use the **Study Guide**.
