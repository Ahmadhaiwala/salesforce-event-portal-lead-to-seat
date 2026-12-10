# Profile sign up and log in (pet-name question)

A visitor now needs a profile before they can see the events.

- **First visit (no profile on the device):** the page opens on *Create your profile*. The first question is
  **"What is your pet's name?"**, then the usual details (name, email, phone, job, qualification, ...). *Create profile*
  on the second screen stores everything on the server (`Portal_Profile__c`) and opens the event page.
- **Every later visit:** the page opens on *Log in*. The visitor gives their email and pet name; the server checks them
  and sends the saved details back. The profile menu shows "Verified with your pet name".
- **Log out** (profile menu, bottom bar "You", booking result page) forgets the profile on the device and returns to *Log in*.
  It replaces the old "Not you? Start over".
- Details edited later (*Edit your details*) are saved to the server too. The email is locked once the profile exists.

## How the pet name is protected
- Stored only as a salted, repeatedly hashed value (`ProfileService.hash`), never as text.
- Compared ignoring case, spaces and punctuation ("Sir Bruno!" = "sirbruno").
- 5 wrong answers lock the profile for 15 minutes. A wrong email and a wrong pet name give the same message.
- A good log in returns a random code kept for the visit (sessionStorage); only its hash is stored. Saving edited
  details needs that code.
- This is a security *question*, not a password: it is much weaker than a password or an emailed code. Treat it as
  light-touch verification. My tickets still looks bookings up by email (see the note in `TicketLookup`).

## To deploy
1. Deploy `objects/Portal_Profile__c`, `classes/ProfileService*`, `lwc/registrationWizard`, `lwc/razorpayCheckout`,
   `staticresources/RazorpayFrame`.
2. Give the **site guest user profile** access to the Apex class `ProfileService` (Experience Builder > Settings >
   guest user profile > Apex Class Access), the same way as `RegistrationHandler` and `TicketLookup`.
3. Nobody needs object access to `Portal_Profile__c`: the class runs `without sharing`. Do not grant read on the hash fields.
4. People who already had details saved on their device have no server profile yet: they see *Log in*, tap
   *New here? Create a profile*, and their saved details are filled in.

## Razorpay window on phones
The payment frame was `100vh` tall, which on a phone is taller than the visible area (browser bars), so the bottom of
the Razorpay window was cut off. It now follows the visible viewport (`100dvh` plus the exact height from
`visualViewport`, updated when the bars slide away or the keyboard opens).
