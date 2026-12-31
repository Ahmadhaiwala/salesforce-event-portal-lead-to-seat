# Service Cloud work on the Event Portal: what was changed

Branch `version-3`, 10 to 16 December 2026. Everything below comes from the git history and the files in the repo.

## In one paragraph

Before this work the portal (Sales Cloud side) took bookings, payments and tickets, and had no way to help a customer
who had a problem. I added a **customer support layer on Service Cloud**: visitors can search FAQs and report a problem
from the public site, the problem becomes a **Case** linked to their booking, it is **routed to the right team queue**,
agents work it in a **Support console** (reply by email, see the booking, refund a payment), and **deadlines (SLA)**
and **escalation** make sure nothing sits unanswered.

## The flow, end to end

1. Visitor opens **Help** on the portal, searches FAQs (Knowledge), or sends a message with a topic (and optionally a registration number).
2. A **Case** is created, linked to the Contact and the booking, with a **priority** set from the topic and how close the event is.
3. The **assignment rule** puts it in the right **queue**; **Omni-Channel** can push it to an available agent.
4. The customer gets a "We got your request" email with the case number.
5. The agent opens it in the **Support Console**, sees the booking and payment, replies from a template, resends a ticket or refunds.
6. **Timers** (first response 1 h, resolve 8 working hours) run on the case; **escalation rules** move overdue cases to the Escalated queue.

## What was built, by area

### 1. Case intake (customer side)
| What | Detail |
|---|---|
| Case fields on Case | `Topic__c` (Payment, Booking change, Seat, Login, Website problem, Event question, Other), `Booking__c`, `Registration_Ref__c`, `Event_Date__c` |
| `SupportCaseService` | Creates a Web case from the portal. Needs the Turnstile security pass, validates every field, finds the Contact by email, links the booking **only if it belongs to that email**, max 5 cases per email per day |
| Priority logic | Payment = High. Event within 48 h (or ended within 24 h) = High; within a week = Medium. Booking change / Seat / Login / Website problem = Medium. Otherwise Low |
| Help button (`helpCenter` LWC) | On every page: FAQ search plus "Still need help?" form. Registration number field appears for Payment, Booking change, Seat and Event question |
| Get help panel | On the ticket page (stage 1), opens a case already tied to that booking |
| Guest access | The guest user can call the FAQ and case classes and read public articles |
| Confirmation email | `SupportEmails` + `SupportCaseService`: "We got your request" with case number, topic and who it is assigned to, sent through the Gmail relay. A failed email never loses the case |

### 2. Knowledge (FAQ)
- Turned on **Lightning Knowledge** (settings), added `Answer__c` field, article layout, `Support_Topics` data category group.
- **14 starter help articles** (seed script) and a publish script. `FaqService` serves the search.

### 3. Teams, queues and routing
| What | Detail |
|---|---|
| Queues | Payments Support, Bookings Support, Technical Support, General Support, Escalated Cases |
| Assignment rule (active) | Payment → Payments. Booking change, Seat → Bookings. Login, Website problem → Technical. Event question, Other → General. Anything else → General |
| Role | `Support Manager` role (receives escalated cases, copied on missed deadlines) |
| Sharing | Case sharing set to **Private**, so each team sees only its own cases |
| Business hours | `Support Hours`: Mon to Sat 09:00 to 18:00, India time |
| Case status | New, Working, Waiting on customer, Escalated, Closed |

### 4. Agent workspace
| What | Detail |
|---|---|
| Apps | **Customer Support** (queue list views, Cases tab) and **Support Console** (for Omni-Channel) |
| Queue list views | One per queue plus Escalated |
| Case page | Custom Lightning page `Support_Case_Page`, new agent layout and compact layout, status quick actions (Waiting on customer, Back to working, Close case) |
| Send reply panel (`supportReply` LWC) | Pick a template (need more info, payment or refund update, case solved), edit, send. Logged on the case. Sent through the Gmail relay so it is actually delivered |
| Permission sets | `Support Agent Access` (cases, tasks, email, contact details), `Support Console Access` (Knowledge), `Support Refund Access` (refunds only) |

### 5. Booking and payment panel on the Case (`supportBooking` LWC + `SupportBookingController`)
- Shows the booking behind the case: attendee, event, seats, booking and payment status, payments list.
- **Link a booking** by registration reference when the case has none.
- **Resend ticket / payment email** to a corrected address (optionally to guests); logged on the case.
- **Refund through Razorpay**: needs the `Support_Process_Refunds` custom permission, a written reason, full amount only, once only, locks the payment so two agents cannot refund together, changes nothing if Razorpay refuses, optionally cancels the booking and returns the seats, and leaves a private case comment.

### 6. Omni-Channel
- Service channel for Cases, queue routing configuration (least active agent), presence statuses (Available, Busy, Online for cases), agent presence config with **capacity 3** items, utility bar.
- Helper scripts to grant presence status access; a demo script (`docs/DEMO_SUPPORT_QUEUE_PICKUP.md`).
- Lesson learned: presence statuses only show in the **Support Console** app, not Customer Support.

### 7. Escalation (committed)
Active escalation rule `Support_Escalation` on Support Hours, ignoring cases waiting on the customer:

| Priority | Alert case owner | Move to Escalated Cases queue |
|---|---|---|
| High | after 2 h | after 9 h |
| Medium | after 9 h | after 27 h |
| Low | after 27 h | after 45 h |

`CaseEscalationHandler` + `CaseEscalationStatus` trigger set status to **Escalated** when the case lands in the Escalated queue. Two alert email templates (slow, escalated).

### 8. SLA timers / Entitlement Management (NEW, not yet committed)
| What | Detail |
|---|---|
| Settings | Entitlement Management turned on, with "stopped time" for milestones |
| Entitlement process `Event_Support_SLA` | Two milestones: **First Response to Customer** 60 min, **Resolve Case** 480 min (8 working hours of Support Hours) |
| Warnings and misses | Warning email 15 min (first response) / 60 min (resolve) before the deadline to the owner; "deadline missed" email to the owner **and the Support Manager role** |
| `CaseSla` + `CaseSlaTrigger` | Gives every new case the "Event Support" entitlement (timers start), **pauses the clock while Waiting on customer**, completes Resolve when the case is closed |
| `EmailMessageSla` trigger | An email an agent sends to the customer completes First Response (an incoming email does not) |
| `supportMilestones` LWC | "Response timers" panel on the Case page: each timer with target, time left or time taken, paused note |
| `CaseSlaSetup` + `seed-entitlement.apex` | Creates the "Event Support" entitlement and gives open cases timers (entitlement is data, so it is created by script) |
| Email templates | `Case_Sla_Warning`, `Case_Sla_Missed` |
| `Route_Support_Cases` flow | Omni routing of new queue-owned cases, failure never blocks case creation. **Status is Draft** |
| Tests | `CaseSlaTest`, 8 test methods |

## Quality
- Apex test classes for the support code: `SupportCaseServiceTest` (11), `SupportBookingControllerTest` (12), `SupportReplyControllerTest` (4), `SupportRoutingTest` (6), `FaqServiceTest` (5), `CaseSlaTest` (8, new).
- Defensive by design: email, SLA and routing problems never stop a case from being created or saved.

## Timeline
| Date | Work |
|---|---|
| 10 Dec | Stage 1: cases from the ticket page. Knowledge turned on, article fields, 14 starter articles |
| 14 Dec | Help button and FAQ, guest access, teams, queues, routing, escalation. Customer Support app, Case page, layouts, reply panel. Omni-Channel |
| 15 Dec | Support Console, contact access, reply sender fixes (delivery) |
| 16 Dec | Booking and payment panel (resend, refund), replies through Gmail relay, customer confirmation email, registration number on the Help form. SLA timers (uncommitted) |

## Things to say if asked
- **Why queues + assignment rules, not Omni only?** Rules route by topic declaratively; Omni then balances load by agent capacity.
- **Why a custom refund permission?** Only Payments agents and managers can move money; it is separate from the normal agent permission set.
- **Why does the clock pause?** If the customer holds the case up, the team should not be penalised.
- **Why a seed script for the entitlement?** Entitlements are records, not metadata, so they cannot be deployed from the repo.

## Honest status notes (so nothing surprises you in the demo)
- The SLA work (section 8) is **uncommitted** on disk; commit it before the presentation so it is on the branch.
- I could not check from the repo whether the SLA metadata is **deployed to the org** or whether `seed-entitlement.apex` has been run. Confirm in the org that the "Event Support" entitlement exists and a new case shows timers.
- `Route_Support_Cases` flow is **Draft** and contains hard-coded record IDs for the service channel and routing config (org specific). Activate it or leave it out of the story; Omni routing is already covered by the queue routing configuration.
- `docs/service-cloud-support.html` is the **original plan** (written before the build). It lists things like a Refund approval process and record types that were not built that way. Use this document for what actually exists.
