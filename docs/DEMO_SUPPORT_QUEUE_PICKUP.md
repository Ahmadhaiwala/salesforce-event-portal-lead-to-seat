# Demo script: support case queue pickup

About 5 minutes. Shows a customer reporting an issue on the portal, the case landing in the right support queue, and an agent picking it up and replying.

## Before you start

- Sign in as admin in one browser profile and keep the Experience Cloud portal open in another (or a private window) as the customer.
- Have at least one open case in the Payments Support queue, or plan to create one live in step 1.
- Use an email address you control for the customer contact if you plan to send the reply for real. Never send to a third party.
- The agents you will switch to (set up in the org):
  - **Demo Event Organizer** works the **Payments Support** and **Bookings Support** queues.
  - **Demo Event Approver** works the **Technical Support** and **General Support** queues.
- Cases the Escalated queue receives come from the escalation rule; it has no routing and is not part of this demo.

## Script (queue pickup, works in any app)

### 1. The customer reports an issue (portal)

1. On the portal, open **Help**. Under **Still need help? Send us a message**, fill in your name and an email address you control.
2. Choose the topic **Payment**, write a short message ("I was charged twice for the AI Masterclass") and click **Send message**. The portal answers with your case number.
3. Say: "The topic decides which team gets it. Payment goes to the Payments team, website problems to Technical, and so on, through a case assignment rule."

### 2. The case lands in the queue (agent view)

1. Sign in as **Demo Event Organizer** and open the **Customer Support** app.
2. Open **Cases** and switch the list view to **Payments Support**.
3. Point out the new case: status **New**, owner **Payments Support** (the queue, not a person).
4. Say: "Nobody owns it yet. Every member of the Payments team sees it here."

### 3. The agent accepts the case

1. Tick the case, then click **Accept**.
2. A toast says you have accepted the case and are now its owner. The owner column changes to the agent.
3. Say: "That is the pickup: a shared queue, one person takes ownership. Other agents no longer see it in the queue."

### 4. Work the case

1. Open the case. The **Conversation** tab shows the activity composer and the **Send reply to customer** panel.
2. Optionally create a task ("Check payment gateway for the duplicate charge") from the composer.
3. Use the status actions on the case to move it forward (for example, to waiting on the customer).

### 5. Send a reply to the customer

1. In **Send reply to customer**, choose a template: **Reply: need more information**, **Reply: payment or refund update** or **Reply: case solved**.
2. The To, Subject and Message fields fill in from the template, using the case contact's details. Edit the message if you like.
3. Click **Send**. The reply is emailed and logged on the case as an email.
4. Say: "The agent never leaves the case, and the history of what the customer was told stays on the record."

### 6. Close the loop

1. Use the template **Reply: case solved**, then close the case with the status actions.
2. Say: "Everything is on the case: who took it, what we sent, and when it was closed."

## Omni-Channel: cases pushed to the agent's inbox

Omni-Channel works in the **Support Console** app (not in the standard "Customer Support" app: the widget is there, but agents are only offered Away/Offline statuses).

1. Sign in as **Demo Event Organizer** and open the app **Support Console** from the App Launcher.
2. Click **Omni-Channel** at the bottom left and set the status to **Online for cases** (green dot). The bar at the bottom reads "Omni-Channel (Online)".
3. A customer reports a Payment or Booking issue on the portal. Within seconds the case appears in the **Inbox** with an accept (tick) and decline (cross) button.
4. Click the tick. The case opens as a console tab and you are the owner.
5. The organizer's capacity is 3 open work items. A fourth case waits in the queue until one is closed or declined.

Notes:
- Only the **Demo Event Organizer** has a Service Cloud User licence, so only they receive pushed cases. The approver still sees the Technical and General queues in the Cases list views (queue pickup, below).
- If the status "Online for cases" is missing, check that you are in **Support Console**.

## If something goes wrong

- **Case is not in the Payments Support view:** check the topic chosen (Payment goes to Payments; Website problem to Technical; Event question and Other to General); Bookings, Technical and General each have their own view.
- **Accept says "Select at least one record":** tick the checkbox first, then click Accept.
- **Reply email does not arrive:** check spam, and confirm the contact's email address; the case still shows the sent email.
- **Need a clean case to demo again:** change a test case's owner back to the Payments Support queue.
