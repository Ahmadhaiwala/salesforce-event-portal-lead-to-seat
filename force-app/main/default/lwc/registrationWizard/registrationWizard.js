import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getOpenEvents from '@salesforce/apex/EventController.getOpenEvents';
import DM_SANS from '@salesforce/resourceUrl/DMSans';
import SPACE_GROTESK from '@salesforce/resourceUrl/SpaceGrotesk';
import EVENT_ART from '@salesforce/resourceUrl/EventArt';
import registerCandidate from '@salesforce/apex/RegistrationHandler.registerCandidate';
import getTurnstileSettings from '@salesforce/apex/RegistrationHandler.getTurnstileSettings';
import startVisit from '@salesforce/apex/RegistrationHandler.startVisit';
import getPaymentSettings from '@salesforce/apex/PaymentController.getPaymentSettings';
import startPayment from '@salesforce/apex/PaymentController.startPayment';
import completePayment from '@salesforce/apex/PaymentController.completePayment';
import findTickets from '@salesforce/apex/TicketLookup.findByEmail';
import signUpProfile from '@salesforce/apex/ProfileService.signUp';
import logInProfile from '@salesforce/apex/ProfileService.logIn';
import saveProfileDetails from '@salesforce/apex/ProfileService.saveDetails';
import { cleanEmailText } from 'c/formUtils';
import { emailError, EMAIL_PATTERN, EMPTY_FORM } from './formRules';
import { formatPrice } from './eventViews';
import {
    store,
    readStore,
    FORM_KEY,
    EVENTS_KEY,
    EVENTS_MAX_AGE_MS,
    PROGRESS_KEY,
    VISIT_KEY,
    VISIT_MAX_AGE_MS,
    AUTH_KEY,
    PET_KEY,
    PAY_KEY
} from './storage';
import * as eventViews from './eventViews';
import * as guestViews from './guestViews';
import * as resultViews from './resultViews';
import * as formRules from './formRules';

const MAX_SEATS_PER_TICKET = 5; // same limit as RegistrationHandler

// Screens: 0 = log in, 1 = your details (sign up starts here), 2 = your work, 3 = event page (landing), 4 = how many seats,
// 5 = result, 6 = my tickets. Nothing past the sign-up and log in screens opens until the profile is verified (authOk).
// The pictures on the event page and booking screens are files in staticresources/EventArt.
const ART = Object.fromEntries(
    [
        ['filterAll', 'filter-all'],
        ['filterOpen', 'filter-open'],
        ['filterAlmost', 'filter-almost'],
        ['filterApproval', 'filter-approval'],
        ['filterInterest', 'filter-interest'],
        ['timeAll', 'time-all'],
        ['timeMorning', 'time-morning'],
        ['timeAfternoon', 'time-afternoon'],
        ['timeEvening', 'time-evening'],
        ['timeNight', 'time-night'],
        ['detailsMorning', 'details-morning'],
        ['detailsAfternoon', 'details-afternoon'],
        ['detailsEvening', 'details-evening'],
        ['detailsNight', 'details-night']
    ].map(([key, file]) => [key, `${EVENT_ART}/${file}.svg`])
);

export default class RegistrationWizard extends LightningElement {
    art = ART;
    step = 3;
    cameFromForm = true;
    form = { ...EMPTY_FORM };
    errors = {};
    selectedEventId;
    events = [];
    query = '';
    wiredEventsResult;
    isSubmitting = false;
    result = {};
    resultEvent = null;
    warning = '';
    errorText = '';
    restored = false;
    // The profile: made on the first visit (sign up asks the pet name first) and verified on every new visit by the
    // email and the pet name (log in). Until authOk the visitor only sees the sign up and log in screens.
    authOk = false;
    authToken = '';
    petName = ''; // the pet name typed on the sign up screen (kept for this visit only)
    loginEmail = '';
    loginPet = '';
    loginBusy = false;
    signUpBusy = false;
    // seat step (4): just a number of seats, no seat is picked
    seatQty = 1;
    // The other people on a group booking, one entry per attendee (see currentGuest). Kept for this visit only:
    // unlike the booker's own details they are never saved on the device.
    guests = [];
    guestsShowAll = false;
    // which attendee's form is open (-1: none, the review)
    openGuest = -1;
    detailsId = null;
    // interest-list popup
    interestEventId = null;
    modalState = ''; // 'form' | 'busy' | 'done'
    modalError = '';
    interestResult = {};
    selectedDate = null; // 'YYYY-MM-DD' or null for all dates
    statusFilter = 'all';
    timeFilter = 'all';
    helpOpen = false; // the Help panel (answers and a message form)
    filtersOpen = true; // phone and PC: the dates and filter buttons are shown (accordion open)
    eventsLoaded = false;
    calendarOpen = false; // the date picker popup (c-event-calendar)
    scrollChipIntoView = false;
    // Turnstile security check: shown only when it is switched on in the org, once, when the site is opened.
    // Passing it earns the visit pass (visitPass below), which is all a booking, an interest-list request or a
    // payment shows later: the visitor is not checked again until the pass runs out.
    turnstileEnabled = false;
    turnstileSiteKey = '';

    // First-visit check: nobody sees the event list until they pass it (and the server refuses the list
    // to anyone without the pass it hands out). visitPass stays undefined until the list may be loaded.
    visitPass;
    settingsLoaded = false;
    gateBusy = false;
    gateError = '';

    // Online payment (Razorpay): on only when the org has switched it on. A priced booking then goes to Razorpay
    // to be paid, and the seats are booked when the visitor comes back with the payment confirmed.
    paymentEnabled = false;
    confirming = false; // true while we ask the server whether the visitor's payment arrived
    payLinkId = ''; // the Razorpay link the visitor came back from
    // Set when the visitor already holds seats for the chosen event: the seat step then offers to add more
    // ({ existing: seats held, ref: reference of the first booking }). The extra seats are one more booking.
    addSeatsInfo = null;
    // Set for a moment when the server says the visitor already holds seats: a popup asks whether to add the new seats to
    // that booking. The form behind it is left exactly as it was ({ existing, ref }).
    addSeatsAsk = null;

    @wire(getPaymentSettings)
    wiredPayment({ data, error }) {
        // if the settings cannot be read, payment simply stays off (the server still enforces its own rules)
        this.paymentEnabled = !error && !!data && data.enabled === true;
    }

    @wire(getTurnstileSettings)
    wiredTurnstile({ data, error }) {
        if (error) {
            // settings could not be read: carry on without the check (the server still enforces it)
            this.settingsLoaded = true;
            this.visitPass = 'open';
        } else if (data) {
            this.turnstileEnabled = data.enabled === true;
            this.turnstileSiteKey = data.siteKey || '';
            this.settingsLoaded = true;
            if (!this.showTurnstile) {
                this.visitPass = 'open'; // check is off: the list loads straight away
            } else {
                const saved = readStore('session', VISIT_KEY);
                if (saved && saved.pass && Date.now() - saved.at < VISIT_MAX_AGE_MS) {
                    this.visitPass = saved.pass;
                }
            }
        }
    }

    get showGate() {
        return this.settingsLoaded && this.showTurnstile && !this.visitPass && this.step !== 5;
    }
    get showHome() {
        return this.step === 3 && this.authOk && this.settingsLoaded && !this.showGate;
    }
    get showLogin() {
        return this.step === 0 && !this.authOk && this.settingsLoaded && !this.showGate;
    }

    // the visitor passed the first check: trade the one-time token for the pass that unlocks the list
    async handleGateToken(event) {
        const token = event.detail.token;
        if (!token || this.gateBusy) return;
        this.gateBusy = true;
        this.gateError = '';
        try {
            const pass = await startVisit({ turnstileToken: token });
            store('session', VISIT_KEY, { pass, at: Date.now() });
            this.visitPass = pass;
        } catch (error) {
            this.gateError = this.errorMessage(error);
            const widget = this.template.querySelector('c-turnstile-check');
            if (widget) widget.reset();
        } finally {
            this.gateBusy = false;
        }
    }

    get showTurnstile() {
        return this.turnstileEnabled && !!this.turnstileSiteKey;
    }

    // The visit pass ran out (the server says so): go back to the entrance check, once. Returns true when that is
    // what the error was, so the caller does not also show it as a failure.
    passExpired(error) {
        if (!this.showTurnstile || !this.errorMessage(error).includes('security check')) return false;
        store('session', VISIT_KEY, null);
        store('session', EVENTS_KEY, null);
        this.events = [];
        this.eventsLoaded = false;
        this.selectedEventId = null;
        this.interestEventId = null;
        this.modalState = '';
        if (this.authOk || this.step > 2) this.step = this.entryStep();
        this.visitPass = undefined;
        return true;
    }

    renderedCallback() {
        this.fitToWindow();
        this.refreshTicketCount();
        // after a date is picked on the calendar, bring its chip into view in the date strip
        if (this.scrollChipIntoView) {
            this.scrollChipIntoView = false;
            const chip = this.template.querySelector('.dates .dc.on');
            if (chip && chip.scrollIntoView) {
                chip.scrollIntoView({ inline: 'center', block: 'nearest' });
            }
        }
    }

    disconnectedCallback() {
        if (this.onResize) {
            window.removeEventListener('resize', this.onResize);
        }
    }

    // The Experience site wraps the component in padding and spacing we do not control, which makes the
    // page a little taller than the window. Measure what sits above and below the wizard and make it
    // exactly fill what is left, so the page never needs a scrollbar.
    fitToWindow() {
        if (window.location.pathname.startsWith('/lightning')) return;
        const root = this.template.querySelector('.wiz');
        if (!root) return;
        const win = window.innerHeight;
        // Measure from a known starting point (wizard as tall as the window, no negative margin) so the
        // old size never matters. Anything the page is taller than the window is padding around the wizard.
        root.style.marginBottom = '0px';
        root.style.setProperty('--wiz-h', win + 'px');
        const above = Math.max(0, root.getBoundingClientRect().top + (window.scrollY || 0));
        const extra = Math.max(0, document.documentElement.scrollHeight - win);
        const below = Math.max(0, extra - above);
        // Fill the window from the wizard's top edge down, and let it sit over the empty strip the
        // theme leaves below it, so no blank band shows at the bottom and the page still does not scroll.
        const h = Math.max(420, win - above);
        root.style.setProperty('--wiz-h', h + 'px');
        root.style.marginBottom = '-' + below + 'px';
        this.fitHeight = h;
    }

    connectedCallback() {
        this.loadFont();
        this.onResize = () => {
            this.fitHeight = 0;
            this.fitToWindow();
        };
        window.addEventListener('resize', this.onResize);
        // Show the last event list straight away (if it is under 10 minutes old); the wire below refreshes it.
        const cached = readStore('session', EVENTS_KEY);
        if (cached && Array.isArray(cached.events) && Date.now() - cached.at < EVENTS_MAX_AGE_MS) {
            this.events = cached.events;
            this.eventsLoaded = true;
        }
        const saved = readStore('local', FORM_KEY);
        if (saved && typeof saved === 'object') {
            this.form = { ...EMPTY_FORM, ...saved };
            // Details saved before the Individual/Company question existed: a typed company means Company.
            if (!this.form.accountType && this.form.company && String(this.form.company).trim()) {
                this.form.accountType = 'Company';
            }
            this.restored = !!(saved.firstName || saved.email);
            this.flagSavedEmail();
        }
        const prog = readStore('session', PROGRESS_KEY);
        if (prog && prog.step >= 1 && prog.step <= 3) {
            // a refresh in the middle of a visit keeps the place and the chosen event
            this.step = prog.step;
            this.selectedEventId = prog.selectedEventId || undefined;
            this.cameFromForm = prog.cameFromForm !== false;
        }
        const auth = readStore('session', AUTH_KEY);
        if (
            auth &&
            auth.token &&
            auth.email &&
            String(auth.email).toLowerCase() === (this.form.email || '').trim().toLowerCase()
        ) {
            this.authOk = true;
            this.authToken = auth.token;
        }
        const petDraft = readStore('session', PET_KEY);
        if (typeof petDraft === 'string') this.petName = petDraft;
        if (!this.authOk && this.step !== 1 && this.step !== 2) {
            this.step = this.entryStep();
        }
        this.loginEmail = (this.form.email || '').trim();
        this.checkReturnFromPayment();
    }

    // where a visitor who is not verified starts: log in when this device already has a profile, otherwise sign up
    entryStep() {
        if (this.authOk) return 3;
        return this.hasProfile ? 0 : 1;
    }

    // Razorpay sends the visitor back here with the payment link in the address. We never trust the address for
    // "did they pay": the server asks Razorpay itself, and only then books the seats.
    checkReturnFromPayment() {
        let linkId = null;
        try {
            linkId = new URLSearchParams(window.location.search).get('razorpay_payment_link_id');
        } catch (e) {
            linkId = null;
        }
        if (!linkId) return;
        try {
            // clean the address so a refresh does not start this again
            window.history.replaceState(window.history.state, '', window.location.pathname + window.location.hash);
        } catch (e) {
            // not important
        }
        const pay = readStore('session', PAY_KEY);
        this.resultEvent = pay && pay.event ? pay.event : null;
        this.payLinkId = linkId;
        this.step = 5;
        this.confirmPayment();
    }

    async confirmPayment() {
        this.confirming = true;
        this.errorText = '';
        try {
            this.result = await completePayment({ linkId: this.payLinkId });
            if (this.result.outcome === 'BOOKED' || this.result.outcome === 'REFUND') {
                store('session', PAY_KEY, null);
                // the seats left on the event page have changed
                if (this.wiredEventsResult) {
                    refreshApex(this.wiredEventsResult).catch(() => {});
                }
            }
        } catch (error) {
            this.result = {
                outcome: 'PENDING_PAYMENT',
                message: 'We could not check your payment just now. Please try again.'
            };
        } finally {
            this.confirming = false;
        }
    }

    // The Razorpay window says the visitor paid. The window's word is not trusted: the server asks Razorpay itself
    // (the same check as coming back from a payment link) and only then books the seats.
    handlePaid() {
        this.warning = '';
        this.errorText = '';
        const pay = readStore('session', PAY_KEY);
        this.resultEvent = pay && pay.event ? pay.event : null;
        this.selectedEventId = null;
        this.step = 5;
        this.confirmPayment();
    }

    // The window was closed (or could not open) without a payment: nothing was booked, and they can try again.
    handlePayClosed(event) {
        const reason = event && event.detail ? event.detail.reason : '';
        if (reason) {
            this.errorText = reason;
        } else {
            this.toast('Payment cancelled', 'Nothing was booked. You can try again whenever you are ready.', 'info');
        }
        store('session', PAY_KEY, null);
    }

    // ---------- My tickets ----------
    handleMyTickets() {
        this.profileMenuOpen = false;
        this.warning = '';
        this.errorText = '';
        this.step = 6;
    }

    handleBackToEvents() {
        this.step = 3;
        this.saveProgress();
    }

    // The little number on the Tickets tab: bookings that are still to come. It is looked up once for each
    // email (and again after a new booking), and My tickets keeps it up to date while it is open.
    upcomingCount = 0;
    countKey = '';
    refreshTicketCount() {
        const email = this.whoEmail;
        if (this.step === 5) {
            this.countKey = ''; // a booking was just made: count again on the next page
            return;
        }
        if (!this.showNav || !this.hasProfile || !this.visitPass || this.showGate) return;
        const key = email.toLowerCase() + '|' + this.visitPass;
        if (key === this.countKey) return;
        this.countKey = key;
        findTickets({ email, visitPass: this.visitPass })
            .then((rows) => {
                const now = Date.now();
                this.upcomingCount = (rows || []).filter(
                    (t) => t.eventStatus !== 'Cancelled' && t.eventStart && new Date(t.eventStart).getTime() >= now
                ).length;
            })
            .catch(() => {
                this.upcomingCount = 0;
            }); // the badge is a nicety, never an error
    }

    handleTicketCount(event) {
        const d = event.detail || {};
        // only the visitor's own email counts, not another one typed into the page
        if (String(d.email || '').toLowerCase() === this.whoEmail.toLowerCase()) {
            this.upcomingCount = d.upcoming || 0;
        }
    }

    get ticketBadge() {
        return this.upcomingCount > 9 ? '9+' : String(this.upcomingCount);
    }
    get hasTicketBadge() {
        return this.upcomingCount > 0;
    }
    get ticketsNavLabel() {
        return this.upcomingCount > 0 ? 'My tickets, ' + this.upcomingCount + ' upcoming' : 'My tickets';
    }
    get whoInitials() {
        const a = (this.form.firstName || '').trim().charAt(0);
        const b = (this.form.lastName || '').trim().charAt(0);
        return (a + b).toUpperCase() || '?';
    }

    // a server error from My tickets: an expired security check sends the visitor back to the check
    handleTicketsFailure(event) {
        this.passExpired(event.detail && event.detail.error);
    }

    handleRecheckPayment() {
        if (!this.confirming && this.payLinkId) {
            this.confirmPayment();
        }
    }

    // A priced seat booking goes through payment when payment is on. A request for a full event (no seat is held yet)
    // and a free event do not: the server decides the same way and refuses a free booking of a priced event.
    get payNow() {
        const e = this.selectedEvent;
        return this.step === 4 && this.paymentEnabled && !!e && e.state === 'OPEN' && Number(e.ticketPrice) > 0;
    }

    // DM Sans is stored in the org (static resource) because the site does not allow fonts from other websites.
    // If it cannot be loaded the page simply keeps the system font.
    loadFont() {
        try {
            if (typeof FontFace === 'undefined' || !document.fonts) return;
            const face = new FontFace('DM Sans', 'url(' + DM_SANS + ') format("woff2")', {
                weight: '400 800',
                style: 'normal'
            });
            face.load()
                .then((f) => document.fonts.add(f))
                .catch(() => {});
            // Space Grotesk: only the numbers on the price tag; without it the tag falls back to DM Sans
            const tagFace = new FontFace('Space Grotesk', 'url(' + SPACE_GROTESK + ') format("woff2")', {
                weight: '300 700',
                style: 'normal'
            });
            tagFace
                .load()
                .then((f) => document.fonts.add(f))
                .catch(() => {});
        } catch (e) {
            // keep the system font
        }
    }

    isProfileComplete() {
        return formRules.isProfileComplete(this.form);
    }

    get hasProfile() {
        return !!(this.form.firstName && this.form.email);
    }
    get whoName() {
        return ((this.form.firstName || '') + ' ' + (this.form.lastName || '')).trim();
    }
    get whoFirstName() {
        return (this.form.firstName || '').trim();
    }
    get whoEmail() {
        return (this.form.email || '').trim();
    }
    // "Software Developer · BlueOrbit Systems", whichever of the two the visitor gave (no company for an individual)
    get whoRole() {
        return [this.form.jobTitle, this.isCompany ? this.form.company : '']
            .filter((t) => t && String(t).trim())
            .join(' · ');
    }

    // ---------- Individual or Company ----------
    get isIndividual() {
        return this.form.accountType === 'Individual';
    }
    get isCompany() {
        return this.form.accountType === 'Company';
    }
    get segIndividualClass() {
        return this.isIndividual ? 'seg-btn seg-on' : 'seg-btn';
    }
    get segCompanyClass() {
        return this.isCompany ? 'seg-btn seg-on' : 'seg-btn';
    }
    handleAccountType(event) {
        const value = event.currentTarget.dataset.value;
        if (value !== 'Individual' && value !== 'Company') return;
        this.form = { ...this.form, accountType: value };
        this.saveForm();
        if (this.errors.accountType || this.errors.company) {
            this.errors = { ...this.errors, accountType: '', company: '' };
        }
    }

    // ---------- profile menu (the avatar and name at the top right) ----------
    profileMenuOpen = false;
    get profileMenuExpanded() {
        return this.profileMenuOpen ? 'true' : 'false';
    }
    toggleProfileMenu() {
        this.profileMenuOpen = !this.profileMenuOpen;
    }
    closeProfileMenu() {
        this.profileMenuOpen = false;
    }
    handleProfileKey(event) {
        if (event.key === 'Escape' && this.profileMenuOpen) {
            this.profileMenuOpen = false;
        }
    }

    // "Edit details": back to the first step, keeping everything typed so far.
    handleEditDetails() {
        this.profileMenuOpen = false;
        this.errors = {};
        this.step = 1;
        this.saveProgress();
    }

    saveForm() {
        store('local', FORM_KEY, this.form);
    }

    saveProgress() {
        const inForm = this.step === 1 || this.step === 2;
        store('session', PROGRESS_KEY, {
            step: inForm ? this.step : 3,
            selectedEventId: inForm ? this.selectedEventId || null : null,
            cameFromForm: this.cameFromForm
        });
    }

    clearSaved() {
        store('local', FORM_KEY, null);
        store('session', PROGRESS_KEY, null);
    }

    @wire(getOpenEvents, { visitPass: '$visitPass' })
    wiredEvents(value) {
        this.wiredEventsResult = value;
        if (value.data) {
            this.events = value.data;
            this.eventsLoaded = true;
            store('session', EVENTS_KEY, { at: Date.now(), events: value.data });
        } else if (value.error) {
            if (this.passExpired(value.error)) {
                // the pass ran out (or was refused): the check is asked for again
            } else {
                this.showError('Could not load events', value.error);
            }
        }
    }
    // On the event-choosing step the page itself does not scroll: only the list of events does.
    get rootClass() {
        return this.step === 3 || this.step === 4 ? 'wiz fixed' : 'wiz';
    }

    get qualificationOptions() {
        return formRules.qualificationOptions(this);
    }

    get jobTitleOptions() {
        return formRules.jobTitleOptions(this);
    }

    // ---------- steps ----------
    get isStep1() {
        return this.step === 1;
    }
    get isStep2() {
        return this.step === 2;
    }
    get isStep3() {
        return this.step === 3;
    }
    get isStep4() {
        return this.step === 4;
    }
    get isStep5() {
        return this.step === 5;
    }
    get isStep6() {
        return this.step === 6;
    }
    // My tickets waits for the security check like the event page, because the lookup needs the visit pass
    get showTickets() {
        return this.step === 6 && this.authOk && this.settingsLoaded && !this.showGate;
    }
    // the top menu shows on the event page and on My tickets
    get showNav() {
        return (this.step === 3 || this.step === 6) && this.authOk;
    }
    get eventsNavClass() {
        return this.step === 3 ? 'sw on' : 'sw';
    }
    get ticketsNavClass() {
        return this.step === 6 ? 'sw on' : 'sw';
    }
    get bottomEventsClass() {
        return this.step === 3 ? 'bbtn on' : 'bbtn';
    }
    get bottomTicketsClass() {
        return this.step === 6 ? 'bbtn on' : 'bbtn';
    }
    get bottomYouClass() {
        return this.profileMenuOpen ? 'bbtn on' : 'bbtn';
    }
    // the bottom bar waits for the security check, like the pages it switches between
    get showBottomBar() {
        return this.showNav && this.settingsLoaded && !this.showGate;
    }
    get showIllustration() {
        return this.step === 1 || this.step === 2;
    }
    get footClass() {
        return this.step === 3 || this.step === 4 ? 'foot' : 'foot narrow';
    }
    get showSides() {
        return (this.step === 1 || this.step === 2) && this.settingsLoaded && !this.showGate;
    }
    get showTrending() {
        return this.step === 3;
    }
    get layoutClass() {
        return this.showSides ? 'layout withsides' : this.step === 3 ? 'layout withright' : 'layout';
    }
    get showEventBar() {
        return (this.step === 1 || this.step === 2 || this.step === 4) && !!this.selectedEvent;
    }

    get eventBar() {
        return eventViews.eventBar(this);
    }

    // "Change event": back to the event page. Nothing typed is lost.
    handleChangeEvent() {
        this.errors = {};
        this.errorText = '';
        this.addSeatsInfo = null;
        this.step = 3;
        this.saveProgress();
    }
    get sideEvents() {
        return eventViews.sideEvents(this);
    }
    get showProgress() {
        return this.step === 1 || this.step === 2 || this.step === 4;
    }
    get showFormBack() {
        return !(this.step === 1 && !this.authOk);
    }
    get emailLocked() {
        return this.authOk;
    }
    get isSigningUp() {
        return !this.authOk;
    }
    get signUpBtnLabel() {
        return this.signUpBusy ? 'Creating your profile...' : 'Create profile';
    }
    get nextLabel() {
        return this.step === 2 && !this.authOk ? this.signUpBtnLabel : 'Next';
    }
    get formTitle1() {
        return this.authOk ? 'Your details' : 'Create your profile';
    }
    get formSub1() {
        return this.authOk
            ? 'Tell us who you are. It takes about a minute.'
            : 'Start with your pet\u2019s name, then tell us who you are. It takes about a minute.';
    }
    get loginTitle() {
        return this.whoFirstName ? 'Welcome back, ' + this.whoFirstName : 'Log in';
    }
    get loginBtnLabel() {
        return this.loginBusy ? 'Checking...' : 'Log in';
    }
    get canGoBack() {
        return this.step === 1 || this.step === 2 || this.step === 4;
    }
    get canGoNext() {
        return this.step === 1 || this.step === 2;
    }
    get selectedEvent() {
        return this.events.find((e) => e.id === this.selectedEventId);
    }
    // Step 4: the visitor chooses how many seats (1 to 5, and never more than are left).
    get submitDisabled() {
        return this.isSubmitting || !this.selectedEventId;
    }
    get isRequest() {
        const e = this.selectedEvent;
        return !!e && e.state === 'REQUEST';
    }
    // ---------- attendees (group booking) ----------
    // The other people on this booking besides the booker, added one page at a time with the arrows: each page is one
    // attendee. A new booking has one attendee for every seat but the booker's own. Seats added to a booking the
    // booker already has: every new seat is for someone else.
    get guestsNeeded() {
        const n = Number(this.seatQty) || 1;
        return Math.max(0, this.addSeatsInfo ? n : n - 1);
    }
    get hasGuests() {
        return this.guestsNeeded > 0;
    }
    // One blank entry for every attendee. Entries are kept when the number of seats goes down, so going 5 -> 3 -> 5
    // does not lose what was typed.
    ensureGuests() {
        const list = this.guests.slice();
        while (list.length < this.guestsNeeded) {
            list.push({ firstName: '', lastName: '', email: '', phone: '', touched: {} });
        }
        this.guests = list;
    }
    // keeps the open page inside the list (-1 when there is no attendee at all)
    clampGuestPage() {
        const n = this.guestsNeeded;
        this.openGuest = n === 0 ? -1 : Math.min(Math.max(this.openGuest, 0), n - 1);
    }
    resetGuests() {
        this.guests = [];
        this.guestsShowAll = false;
        this.ensureGuests();
        this.openGuest = 0;
        this.clampGuestPage();
    }
    guestProblems(g, i) {
        return guestViews.guestProblems(this, g, i);
    }
    guestHasProblems(g, i) {
        return guestViews.guestHasProblems(this, g, i);
    }
    // "Attendee 2" ...: the booker is person 1 on a new booking; when seats are added the booker is already on the
    // booking, so the new attendees start at 1.
    guestNumber(i) {
        return i + (this.addSeatsInfo ? 1 : 2);
    }
    // everyone on this booking, the booker counted when it is a new booking
    get guestsTotal() {
        return this.guestsNeeded + (this.addSeatsInfo ? 0 : 1);
    }
    get currentGuest() {
        return guestViews.currentGuest(this);
    }
    get pagerTitle() {
        return 'Attendee ' + this.guestNumber(this.openGuest) + ' of ' + this.guestsTotal;
    }
    get pagerSub() {
        return 'Each gets their own ticket by email';
    }
    get prevDisabled() {
        return this.openGuest <= 0;
    }
    get nextDisabled() {
        return this.openGuest >= this.guestsNeeded - 1;
    }
    get guestDots() {
        return guestViews.guestDots(this);
    }
    get guestChairs() {
        return guestViews.guestChairs(this);
    }
    get guestsIncomplete() {
        if (!this.hasGuests) return false;
        return this.guests.slice(0, this.guestsNeeded).some((g, i) => this.guestHasProblems(g, i));
    }
    get guestsHint() {
        const n = this.guestsNeeded;
        return (
            'Fill in the name and email of ' +
            (n === 1 ? 'the other attendee' : 'all ' + n + ' other attendees') +
            ' to continue.'
        );
    }
    get soloNote() {
        return 'One seat, just for ' + (this.form.firstName || 'you') + '. Tap a second chair to bring someone along.';
    }
    // ---------- seats ----------
    get seatCap() {
        const e = this.selectedEvent;
        return e && e.state === 'OPEN' ? Math.min(MAX_SEATS_PER_TICKET, e.seatsLeft || 0) : MAX_SEATS_PER_TICKET;
    }
    // the row of chairs that picks how many seats: 1 to 5, the chairs up to the chosen number are filled
    get seatPicks() {
        const out = [];
        for (let k = 1; k <= MAX_SEATS_PER_TICKET; k++) {
            out.push({
                key: 'sp' + k,
                k,
                cls: 's3c' + (k <= this.seatQty ? ' on' : '') + (k === this.seatQty ? ' cur' : ''),
                word: k === 1 ? 'seat' : 'seats',
                disabled: this.isSubmitting || k > this.seatCap,
                label: k + (k === 1 ? ' seat' : ' seats')
            });
        }
        return out;
    }
    get seatWord() {
        return this.seatQty === 1 ? 'seat' : 'seats';
    }
    // "Seats": the price of one ticket and what is left
    get seatsSubline() {
        const p = this.priceSummary;
        const bar = this.eventBar;
        const parts = [];
        if (this.addSeatsInfo && this.addSeatsInfo.ref) parts.push('Adding to ' + this.addSeatsInfo.ref);
        if (p) parts.push(p.showTotal ? p.unit + ' each' : 'Free');
        if (bar) parts.push(bar.seats);
        return parts.join(' \u00B7 ');
    }
    get hasPriceLine() {
        const p = this.priceSummary;
        return !!p && p.showTotal;
    }
    get priceLineText() {
        const p = this.priceSummary;
        return p ? this.seatsText + ' \u00D7 ' + p.unit : '';
    }
    get freeLineText() {
        return this.seatsText + (this.priceSummary ? ' \u00B7 Free' : '');
    }
    // The main button. While an attendee still needs details it moves on to the next one; once every attendee is
    // complete the same button books the seats (or pays for them).
    get seatActionLabel() {
        return this.guestsIncomplete ? 'Next attendee' : this.seatSubmitLabel;
    }

    get seatStepTitle() {
        return 'Seats';
    }
    get qtyHint() {
        return this.isRequest
            ? 'A person will decide on your request. Seats are given out when it is approved.'
            : 'Your seats are held as soon as you book.';
    }
    get seatsText() {
        return this.seatQty + (this.seatQty === 1 ? ' seat' : ' seats');
    }
    // The price breakdown on the seat step: one ticket, how many, and the total. Empty when the event has no price.
    get priceSummary() {
        const e = this.selectedEvent;
        if (!e || e.ticketPrice === null || e.ticketPrice === undefined) return null;
        const unit = Number(e.ticketPrice);
        return {
            unit: formatPrice(unit),
            seats: this.seatQty,
            showTotal: unit > 0,
            total: formatPrice(unit * this.seatQty),
            totalLabel: this.isRequest ? 'Total if approved' : 'Total'
        };
    }
    get hasPriceSummary() {
        return !!this.priceSummary;
    }
    get seatSubmitLabel() {
        const p = this.priceSummary;
        const n = this.seatQty;
        const more = this.addSeatsInfo ? n + ' more ' + (n === 1 ? 'seat' : 'seats') : this.seatsText;
        if (this.payNow && p && p.showTotal) {
            return 'Pay ' + p.total + ' for ' + more;
        }
        if (this.addSeatsInfo && !this.payNow) {
            return (this.isRequest ? 'Ask for ' : 'Add ') + more;
        }
        const total = p && p.showTotal && !this.isRequest ? ' · ' + p.total : '';
        return (this.isRequest ? 'Send request for ' : 'Book ') + this.seatsText + total;
    }
    get noEvents() {
        return this.eventsLoaded && this.events.length === 0;
    }
    get loadingEvents() {
        return !this.eventsLoaded && this.events.length === 0;
    }
    get skeletons() {
        return [1, 2, 3, 4].map((n) => ({ n }));
    }
    get noMatches() {
        return this.events.length > 0 && this.cards.length === 0;
    }
    get whoInitial() {
        return (this.form.firstName || '?').trim().charAt(0).toUpperCase();
    }
    get selectedIsFull() {
        const ev = this.events.find((e) => e.id === this.selectedEventId);
        return !!ev && ev.state === 'FULL';
    }

    get stepItems() {
        const all = [
            [1, 'Your details'],
            [2, 'Your work'],
            [4, 'Choose seats']
        ];
        // before the profile exists there are only the two sign up steps
        return (this.authOk ? all : all.slice(0, 2)).map(([stepNo, label], i) => {
            const done = stepNo < this.step;
            const cur = stepNo === this.step;
            return {
                n: String(stepNo),
                label,
                mark: done ? '\u2713' : String(i + 1),
                cssClass: 'step' + (done ? ' done' : '') + (cur ? ' cur' : '')
            };
        });
    }

    get cls() {
        const c = (k) => (this.errors[k] ? 'input input-bad' : 'input');
        return {
            firstName: c('firstName'),
            lastName: c('lastName'),
            email: c('email'),
            petName: c('petName'),
            loginEmail: c('loginEmail'),
            loginPet: c('loginPet'),
            jobTitle: c('jobTitle'),
            qualification: c('qualification'),
            company: c('company'),
            yearsOfExperience: c('yearsOfExperience')
        };
    }

    get dateChips() {
        return eventViews.dateChips(this);
    }
    // the calendar button shows today like a phone calendar icon
    get calWeekday() {
        return ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'][new Date().getDay()];
    }
    get calDayNum() {
        return String(new Date().getDate());
    }
    get allDateClass() {
        return 'dc dcall' + (this.selectedDate === null ? ' on' : '');
    }
    get eventCountText() {
        return this.events.length + (this.events.length === 1 ? ' event' : ' events');
    }

    get statusChips() {
        return eventViews.statusChips(this);
    }

    get timeChips() {
        return eventViews.timeChips(this);
    }

    handleTime(event) {
        const key = event.currentTarget.dataset.key;
        this.timeFilter = key === this.timeFilter ? 'all' : key;
    }

    handleDate(event) {
        const key = event.currentTarget.dataset.key;
        this.selectedDate = key === 'all' || key === this.selectedDate ? null : key;
    }

    handleStatus(event) {
        this.statusFilter = event.currentTarget.dataset.key;
    }

    // ---------- calendar popup: pick an exact date instead of scrolling the date strip ----------
    // Dates that have at least one event are marked and can be picked; the other dates are greyed out.
    get hasEventDates() {
        return this.dateChips.length > 0;
    }
    get noCalendar() {
        return !this.hasEventDates;
    }

    get eventDayCounts() {
        return eventViews.eventDayCounts(this);
    }

    openCalendar() {
        this.calendarOpen = true;
    }

    closeCalendar() {
        this.calendarOpen = false;
    }

    // a day (or "all dates") chosen in the date picker: filter by it and bring its chip into view
    handleCalendarPick(event) {
        this.selectedDate = event.detail.date;
        this.scrollChipIntoView = !!this.selectedDate;
        this.calendarOpen = false;
    }

    get cards() {
        return eventViews.cards(this);
    }

    get detailsEvent() {
        return eventViews.detailsEvent(this);
    }
    get hasDetails() {
        return !!this.detailsId;
    }
    openDetails(event) {
        event.stopPropagation();
        this.detailsId = event.currentTarget.dataset.id;
    }
    closeDetails() {
        this.detailsId = null;
    }
    // the pinned button on the details sheet: close it and start the booking for that event
    handleDetailsAction(event) {
        const id = event.currentTarget.dataset.id;
        this.detailsId = null;
        return this.handleSelect({ currentTarget: { dataset: { id } } });
    }
    stopClick(event) {
        event.stopPropagation();
    }

    get resultKind() {
        return resultViews.resultKind(this);
    }
    get resultClass() {
        return 'result ' + this.resultKind;
    }
    // "Check again" shows when we came back from Razorpay and the payment has not arrived yet
    get canRecheck() {
        return this.resultKind === 'waiting' && !!this.payLinkId;
    }
    // seats were added to an earlier booking: the answer says how many the visitor holds in all
    get hasGuestNames() {
        return Array.isArray(this.result.guestNames) && this.result.guestNames.length > 0;
    }
    get hasMoreSeats() {
        return Number(this.result.totalSeats) > Number(this.result.seatCount);
    }
    get resultIcon() {
        return resultViews.resultIcon(this);
    }
    get resultTitle() {
        return resultViews.resultTitle(this);
    }
    get resultSub() {
        return resultViews.resultSub(this);
    }
    get resultRows() {
        return resultViews.resultRows(this);
    }

    get ticketClass() {
        return resultViews.ticketClass(this);
    }
    get ticketName() {
        return this.resultEvent ? this.resultEvent.name : '';
    }
    get ticketRows() {
        return resultViews.ticketRows(this);
    }
    get ticketRef() {
        return resultViews.ticketRef(this);
    }
    get ticketNote() {
        return resultViews.ticketNote(this);
    }
    // ---------- handlers ----------
    handleChange(event) {
        const { name, value } = event.target;
        let v = value;
        if (name === 'yearsOfExperience') {
            v = value === '' || value === null ? null : parseInt(value, 10);
        }
        this.form = { ...this.form, [name]: v };
        this.saveForm();
        if (name === 'email') {
            // change fires when the person leaves the field, so a bad address is flagged right away
            this.errors = { ...this.errors, email: emailError(v) };
        } else if (this.errors[name]) {
            this.errors = { ...this.errors, [name]: '' };
        }
    }

    // Runs on every keystroke and paste: characters an email can never contain (a slash, backslash, space,
    // comma ...) are removed straight away, and a second @ is dropped, so a wrong address cannot be typed.
    handleEmailInput(event) {
        const raw = event.target.value || '';
        const clean = cleanEmailText(raw);
        if (clean !== raw) {
            event.target.value = clean;
            this.errors = { ...this.errors, email: 'Emails can only use letters, numbers and . _ % + -' };
        } else if (this.errors.email && EMAIL_PATTERN.test(clean)) {
            this.errors = { ...this.errors, email: '' };
        }
        this.form = { ...this.form, email: clean };
    }

    // A saved address that is not valid (saved by an older version of the form, say) is flagged under the field
    // at once, instead of waiting for the person to click into it and out again.
    flagSavedEmail() {
        const e = (this.form.email || '').trim();
        if (e && !EMAIL_PATTERN.test(e)) {
            this.errors = { ...this.errors, email: 'Enter a valid email address.' };
        }
    }

    get sbarCls() {
        return 'sbar' + (this.query ? ' has' : '');
    }

    handleOpenHelp() {
        this.profileMenuOpen = false;
        this.helpOpen = true;
    }

    handleCloseHelp() {
        this.helpOpen = false;
    }

    // ---------- search bar and the Filters button on its side ----------
    get filterCount() {
        return (
            (this.selectedDate !== null ? 1 : 0) +
            (this.statusFilter !== 'all' ? 1 : 0) +
            (this.timeFilter !== 'all' ? 1 : 0)
        );
    }

    // Filters button: show or hide the dates and filter buttons. On a phone that has been scrolled down, the panel is
    // out of sight, so the button glides back up to it (opening it if needed) instead of hiding it.
    toggleFilterPanel(event) {
        const home = this.template.querySelector('.home');
        const phone =
            typeof window !== 'undefined' && window.matchMedia && window.matchMedia('(max-width: 640px)').matches;
        if (phone && home && home.scrollTop > 40) {
            this.filtersOpen = true;
            if (home.scrollTo) {
                home.scrollTo({ top: 0, behavior: 'smooth' });
            }
        } else {
            this.filtersOpen = !this.filtersOpen;
        }
        if (event && event.currentTarget) {
            event.currentTarget.blur();
        }
    }
    get filtersExpanded() {
        return this.filtersOpen ? 'true' : 'false';
    }
    get ftogCls() {
        return 'ftog' + (this.filtersOpen ? ' open' : '') + (this.filterCount > 0 ? ' active' : '');
    }
    get fpanelCls() {
        return 'fpanel' + (this.filtersOpen ? '' : ' shut');
    }

    // while the panel is hidden, a line under the search box says what is picked
    get showActiveFilters() {
        return !this.filtersOpen && this.filterCount > 0;
    }
    get filterSummary() {
        return eventViews.filterSummary(this);
    }

    // Clear next to that line: resets the date, status and time buttons (the search text stays)
    handleClearChipFilters() {
        this.selectedDate = null;
        this.statusFilter = 'all';
        this.timeFilter = 'all';
    }

    // status line under the filters (PC): how many events are showing, and a way to reset
    get listCount() {
        return this.cards.length;
    }
    get totalCount() {
        return this.events.length;
    }
    get eventWord() {
        return this.events.length === 1 ? 'event' : 'events';
    }
    get showStatusLine() {
        return !this.loadingEvents && this.events.length > 0;
    }
    get hasFilters() {
        return this.selectedDate !== null || this.statusFilter !== 'all' || this.timeFilter !== 'all' || !!this.query;
    }

    handleClearFilters() {
        this.selectedDate = null;
        this.statusFilter = 'all';
        this.timeFilter = 'all';
        this.query = '';
    }

    handleSearch(event) {
        this.query = event.target.value || '';
    }

    // Clicking an event on the event page starts the booking.
    //   details already saved on this device -> straight to the seat page
    //   otherwise                            -> your details, your work, then the seat page
    async handleSelect(event) {
        const id = event.currentTarget.dataset.id;
        const ev = this.events.find((e) => e.id === id);
        if (!ev) return;
        this.warning = '';
        this.errorText = '';
        // Full event, no special requests: a popup on this page, no booking steps at all.
        if (ev.state === 'FULL') {
            this.interestEventId = id;
            this.modalError = '';
            this.errors = {};
            this.flagSavedEmail();
            if (this.isProfileComplete()) {
                await this.submitInterest();
            } else {
                this.modalState = 'form';
            }
            return;
        }
        this.selectedEventId = id;
        this.flagSavedEmail();
        if (this.isProfileComplete()) {
            this.cameFromForm = false;
            this.handleToSeats();
        } else {
            this.cameFromForm = true;
            this.step = 1;
            this.saveProgress();
        }
    }

    // ---------- interest-list popup ----------
    get showInterest() {
        return !!this.interestEventId;
    }
    get modalIsForm() {
        return this.modalState === 'form';
    }
    get modalIsBusy() {
        return this.modalState === 'busy';
    }
    get modalIsDone() {
        return this.modalState === 'done';
    }
    get interestEvent() {
        const e = this.events.find((x) => x.id === this.interestEventId);
        if (!e) return { name: '', when: '' };
        const d = e.startDate ? new Date(e.startDate) : null;
        return {
            name: e.name,
            when: d
                ? d.toLocaleDateString([], { day: '2-digit', month: 'short', year: 'numeric' }) +
                  ', ' +
                  d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
                : ''
        };
    }
    get modalTitle() {
        if (this.modalIsDone)
            return this.interestResult.outcome === 'ALREADY'
                ? "You're already on the list"
                : "You're on the interest list";
        return 'Join the interest list';
    }
    get modalMessage() {
        if (this.interestResult.outcome === 'ALREADY') return this.interestResult.message;
        return "This event is full. We'll email you if a seat opens up.";
    }

    validateProfile() {
        this.errors = formRules.profileErrors(this);
        return Object.keys(this.errors).length === 0;
    }

    handleInterestSubmit() {
        if (!this.validateProfile()) return;
        this.saveForm();
        this.submitInterest();
    }

    async submitInterest() {
        this.modalState = 'busy';
        this.modalError = '';
        try {
            const res = await registerCandidate({
                input: { ...this.form, eventId: this.interestEventId, visitPass: this.visitPass }
            });
            await refreshApex(this.wiredEventsResult);
            this.interestResult = res;
            if ((res.outcome === 'FULL' && res.interestRecorded) || res.outcome === 'ALREADY') {
                this.modalState = 'done';
            } else {
                this.modalError = res.message || 'Something went wrong. Please try again.';
                this.modalState = 'form';
            }
        } catch (error) {
            if (!this.passExpired(error)) {
                this.modalError = this.errorMessage(error);
                this.modalState = 'form';
            }
        }
    }

    closeInterest() {
        this.interestEventId = null;
        this.modalState = '';
        this.modalError = '';
        this.errors = {};
    }

    handleKey(event) {
        if (event.key === 'Enter' || event.key === ' ') {
            event.preventDefault();
            this.handleSelect(event);
        }
    }

    validate() {
        this.errors = formRules.stepErrors(this);
        return Object.keys(this.errors).length === 0;
    }

    async handleNext() {
        if (!this.validate()) return;
        this.saveForm();
        if (this.step === 1) {
            this.step = 2;
            this.saveProgress();
        } else if (this.step === 2) {
            if (!this.authOk) {
                // first visit: this is where the profile (with the pet name) is created
                if (!(await this.completeSignUp())) return;
            } else {
                this.syncProfile();
            }
            if (this.selectedEventId) {
                this.cameFromForm = true;
                if (this.selectedIsFull) {
                    // the event filled up while they were typing: the interest-list popup takes over
                    this.interestEventId = this.selectedEventId;
                    this.selectedEventId = null;
                    this.modalError = '';
                    this.step = 3;
                    this.saveProgress();
                    await this.submitInterest();
                } else {
                    this.handleToSeats();
                }
            } else {
                this.step = 3; // no event picked yet (they came here from "Edit details")
                this.saveProgress();
            }
        }
    }

    handleBack() {
        this.errors = {};
        if (this.step === 4) {
            this.errorText = '';
            this.addSeatsInfo = null;
            this.step = this.cameFromForm ? 2 : 3;
        } else if (this.step === 2) {
            this.step = 1;
        } else if (this.step === 1) {
            this.step = 3;
        }
        this.saveProgress();
    }

    // To the seat page: choose how many seats (an event that is open, or full but taking special requests).
    handleToSeats() {
        if (!this.selectedEventId) return;
        this.errorText = '';
        this.seatQty = 1;
        this.addSeatsInfo = null;
        this.resetGuests();
        this.step = 4;
        this.saveProgress();
    }

    // Seat chairs: tapping the third chair means three seats. A new seat adds a blank attendee at the end; a removed seat drops the last.
    handleSeatPick(event) {
        this.setSeats(event.detail.seats);
    }
    setSeats(n) {
        const q = Math.max(1, Math.min(n, this.seatCap));
        if (q === this.seatQty) return;
        this.seatQty = q;
        this.ensureGuests();
        this.clampGuestPage();
    }

    // Guest email boxes: wrong characters are dropped as the person types or pastes, like the booker's own box.
    handleGuestValue(event) {
        const { index, field, value, touched } = event.detail;
        this.setGuest(index, field, value, touched);
    }
    setGuest(i, field, value, touch) {
        const list = this.guests.slice();
        if (!list[i]) return;
        const touched = { ...(list[i].touched || {}) };
        if (touch) touched[field] = true;
        list[i] = { ...list[i], [field]: value, touched };
        this.guests = list;
    }
    // Enter in an attendee box does what the button does. The box's value is saved first: Enter can arrive before
    // the field's own change event.
    // Enter in an attendee box: keep what was typed and move to the next person
    handleGuestEnter(event) {
        const { index, field, value } = event.detail;
        this.setGuest(index, field, value, true);
        this.handleAttendeeNext();
    }
    // The arrows and dots move between attendees; nothing typed is lost.
    handleGuestPrev() {
        this.openGuest = Math.max(0, this.openGuest - 1);
    }
    handleGuestNext() {
        this.openGuest = Math.min(this.guestsNeeded - 1, this.openGuest + 1);
    }
    handleGuestOpen(event) {
        const i = event.detail.index;
        if (i >= 0 && i < this.guestsNeeded) this.openGuest = i;
    }
    // The main button while an attendee still needs details: check the open attendee (the messages show under the
    // fields), then go to the next attendee who needs details. When none is left the button books the seats.
    handleAttendeeNext() {
        const i = this.openGuest;
        const g = this.guests[i];
        if (!g) return;
        const list = this.guests.slice();
        list[i] = { ...g, touched: { firstName: true, lastName: true, email: true, phone: true } };
        this.guests = list;
        this.errorText = '';
        if (this.guestHasProblems(list[i], i)) return;
        const needed = this.guestsNeeded;
        for (let k = 1; k < needed; k++) {
            const j = (i + k) % needed;
            if (this.guestHasProblems(this.guests[j], j)) {
                this.openGuest = j;
                this.focusOpenAttendee();
                return;
            }
        }
    }
    focusOpenAttendee() {
        // after the page has drawn the new attendee
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => {
            const picker = this.template.querySelector('c-seat-picker');
            if (picker) picker.focusAttendee();
        }, 0);
    }

    async handleSubmit() {
        if (!this.selectedEventId) return;
        if (this.step === 4 && this.guestsIncomplete) {
            this.handleAttendeeNext();
            return;
        }
        this.isSubmitting = true;
        this.errorText = '';
        const chosen = this.events.find((e) => e.id === this.selectedEventId);
        try {
            const input = { ...this.form, eventId: this.selectedEventId, visitPass: this.visitPass };
            if (this.step === 4) {
                input.seatCount = this.seatQty;
                if (this.addSeatsInfo) {
                    input.addSeats = true;
                }
                // the other people on the booking: the server needs one for every seat that is not the booker's
                input.guests = this.guests.slice(0, this.guestsNeeded).map((g) => ({
                    firstName: (g.firstName || '').trim(),
                    lastName: (g.lastName || '').trim(),
                    email: (g.email || '').trim(),
                    phone: (g.phone || '').trim()
                }));
            }
            if (this.payNow) {
                // Pay first, then book: the server makes the order and the Razorpay window opens right here on the page.
                const start = await startPayment({ input });
                if (start && start.alreadyRegistered) {
                    // they already hold seats: ask whether to add more instead of failing
                    this.askMoreSeats(start.existingSeats, start.registrationRef);
                    return;
                }
                const checkout = this.template.querySelector('c-razorpay-checkout');
                if (!start || !start.orderId || !start.keyId || !checkout) {
                    throw new Error('We could not start the payment. Please try again.');
                }
                store('session', PAY_KEY, { event: chosen || null, at: Date.now() });
                this.payLinkId = start.orderId; // what the server checks with Razorpay once the window says "paid"
                checkout.open({
                    key: start.keyId,
                    orderId: start.orderId,
                    amountPaise: start.amountPaise,
                    description: start.description,
                    name: start.payerName,
                    email: start.payerEmail
                });
                return; // the payment window is now open on this page
            }
            const res = await registerCandidate({ input });
            if (res.outcome === 'ALREADY' && this.step === 4 && !this.addSeatsInfo) {
                this.askMoreSeats(res.existingSeats, res.registrationName);
                return;
            }
            await refreshApex(this.wiredEventsResult);
            if (res.outcome === 'FULL' && !res.interestRecorded) {
                this.warning = res.message;
                this.selectedEventId = null;
                this.step = 3;
                this.saveProgress();
            } else {
                this.result = res;
                this.resultEvent = chosen || null;
                this.step = 5;
                this.selectedEventId = null;
                this.saveProgress();
            }
        } catch (error) {
            if (!this.passExpired(error)) {
                this.showError('Registration failed', error);
            }
        } finally {
            this.isSubmitting = false;
        }
    }

    // The visitor already holds seats for this event. Nothing on the form changes: a popup asks whether to add the new
    // seats to that booking. "Keep editing" closes it; the button adds them.
    askMoreSeats(existing, ref) {
        this.addSeatsAsk = { existing: Number(existing) || 1, ref: ref || '' };
        this.errorText = '';
    }
    get hasAddAsk() {
        return !!this.addSeatsAsk;
    }
    // The booker's own seat is already on the booking, so the attendees typed so far are the new seats. With no
    // attendee typed (one seat) it is one more seat, whose person is filled in next.
    get askNewSeats() {
        return Math.max(1, (Number(this.seatQty) || 1) - 1);
    }
    get askTitle() {
        const a = this.addSeatsAsk;
        return a ? 'You already have ' + a.existing + (a.existing === 1 ? ' seat' : ' seats') : '';
    }
    get askSub() {
        const a = this.addSeatsAsk;
        const e = this.selectedEvent;
        if (!a) return '';
        return (e ? e.name : 'This event') + (a.ref ? ' \u00B7 ' + a.ref : '');
    }
    get askBody() {
        const k = this.askNewSeats;
        const seats = k + (k === 1 ? ' more seat' : ' more seats');
        const lead =
            this.seatQty > 1
                ? 'Add ' +
                  (k === 1 ? 'the attendee' : 'the ' + k + ' attendees') +
                  ' you filled in to this booking as ' +
                  seats +
                  '.'
                : 'Add ' + seats + " to this booking? You will enter that person's details next.";
        const tail = this.payNow
            ? ' You only pay for the extra seats.'
            : this.isRequest
              ? ' A person will decide on the extra seats.'
              : '';
        return lead + tail;
    }
    get askPrice() {
        const p = this.priceSummary;
        if (!p || !p.showTotal || this.isRequest) return '';
        const e = this.selectedEvent;
        return formatPrice(Number(e.ticketPrice) * this.askNewSeats);
    }
    get askButton() {
        return (
            (this.isRequest ? 'Ask for ' : 'Add ') +
            this.askNewSeats +
            (this.askNewSeats === 1 ? ' more seat' : ' more seats')
        );
    }
    handleAskCancel() {
        this.addSeatsAsk = null;
    }
    handleAskConfirm() {
        const a = this.addSeatsAsk;
        if (!a) return;
        this.addSeatsAsk = null;
        this.addSeatsInfo = a;
        // what was typed stays: the attendees are now the new seats
        this.seatQty = this.askNewSeats;
        this.ensureGuests();
        this.clampGuestPage();
        this.errorText = '';
        const list = this.guests.slice(0, this.guestsNeeded);
        const first = list.findIndex((g, i) => this.guestHasProblems(g, i));
        if (first === -1) {
            this.handleSubmit();
        } else {
            this.openGuest = first;
            this.focusOpenAttendee();
        }
    }

    // "Register for another event": keep the person's details and go straight back to choosing an event.
    handleRegisterAnother() {
        this.selectedEventId = null;
        this.warning = '';
        this.errorText = '';
        this.result = {};
        this.resultEvent = null;
        this.query = '';
        this.step = this.entryStep();
        this.saveProgress();
    }

    // "Log out": forget the profile on this device and go to the log in screen.
    handleReset() {
        this.profileMenuOpen = false;
        this.clearSaved();
        this.authOk = false;
        this.authToken = '';
        this.petName = '';
        this.loginEmail = '';
        this.loginPet = '';
        store('session', AUTH_KEY, null);
        store('session', PET_KEY, null);
        this.upcomingCount = 0;
        this.countKey = '';
        this.restored = false;
        this.form = { ...EMPTY_FORM };
        this.errors = {};
        this.resetGuests();
        this.selectedEventId = null;
        this.warning = '';
        this.errorText = '';
        this.result = {};
        this.resultEvent = null;
        this.query = '';
        this.cameFromForm = true;
        this.step = 0;
    }

    // ---------- sign up and log in ----------
    petNameValid(text) {
        return String(text || '').replace(/[^\p{L}\p{N}]/gu, '').length >= 2;
    }

    handlePetInput(event) {
        this.petName = event.target.value || '';
        store('session', PET_KEY, this.petName);
        if (this.errors.petName) this.errors = { ...this.errors, petName: '' };
    }

    // Create profile: the pet name and the details are stored on the server (the pet name only as a hash).
    // Returns true when the profile exists and the visitor is verified.
    async completeSignUp() {
        if (this.signUpBusy) return false;
        this.signUpBusy = true;
        this.errorText = '';
        try {
            const email = (this.form.email || '').trim();
            const res = await signUpProfile({
                email,
                petName: this.petName,
                details: JSON.stringify(this.form),
                visitPass: this.visitPass
            });
            if (!res || !res.ok) {
                this.errorText = (res && res.message) || 'Your profile could not be created. Please try again.';
                if (/log in/i.test(this.errorText)) {
                    // this email already has a profile: the log in screen is one click away
                    this.loginEmail = email;
                }
                return false;
            }
            this.setVerified(email, res.token);
            return true;
        } catch (error) {
            if (!this.passExpired(error)) this.showError('Could not create your profile', error);
            return false;
        } finally {
            this.signUpBusy = false;
        }
    }

    // The visitor proved who they are (sign up or log in): the rest of the page opens for this visit.
    setVerified(email, token) {
        this.authOk = true;
        this.authToken = token || '';
        this.petName = '';
        this.loginPet = '';
        this.errorText = '';
        store('session', AUTH_KEY, { email, token });
        store('session', PET_KEY, null);
        this.saveForm();
    }

    // Edited details go to the server too (with the code from this visit's log in). A failure is not shown:
    // the details are kept on this device, and the next log in simply brings back the last version the server has.
    syncProfile() {
        if (!this.authOk || !this.authToken) return;
        saveProfileDetails({
            email: (this.form.email || '').trim(),
            token: this.authToken,
            details: JSON.stringify(this.form),
            visitPass: this.visitPass
        }).catch(() => {});
    }

    handleLoginEmail(event) {
        const clean = cleanEmailText(event.target.value);
        if (clean !== event.target.value) event.target.value = clean;
        this.loginEmail = clean;
        if (this.errors.loginEmail) this.errors = { ...this.errors, loginEmail: '' };
    }

    handleLoginPet(event) {
        this.loginPet = event.target.value || '';
        if (this.errors.loginPet) this.errors = { ...this.errors, loginPet: '' };
    }

    handleLoginKey(event) {
        if (event.key === 'Enter') {
            event.preventDefault();
            this.handleLogin();
        }
    }

    // Log in: the email and the pet name are checked on the server; the saved details come back with the answer.
    async handleLogin() {
        if (this.loginBusy) return;
        const email = (this.loginEmail || '').trim();
        const errors = {};
        if (!email || !EMAIL_PATTERN.test(email)) errors.loginEmail = 'Enter the email you signed up with.';
        if (!this.petNameValid(this.loginPet)) errors.loginPet = 'Enter your pet\u2019s name.';
        this.errors = errors;
        if (Object.keys(errors).length) return;
        this.loginBusy = true;
        this.errorText = '';
        try {
            const res = await logInProfile({ email, petName: this.loginPet, visitPass: this.visitPass });
            if (!res || !res.ok) {
                this.errorText = (res && res.message) || 'We could not log you in. Please try again.';
                this.loginPet = '';
                return;
            }
            let details = {};
            try {
                details = JSON.parse(res.details || '{}');
            } catch (e) {
                details = {};
            }
            this.form = { ...EMPTY_FORM, ...details, email };
            this.restored = false;
            this.errors = {};
            this.setVerified(email, res.token);
            this.countKey = '';
            this.step = 3;
            this.saveProgress();
        } catch (error) {
            if (!this.passExpired(error)) this.showError('Could not log you in', error);
        } finally {
            this.loginBusy = false;
        }
    }

    // "New here? Create a profile": the sign up form, with anything already typed or saved on this device filled in
    handleStartSignUp() {
        this.errors = {};
        this.errorText = '';
        this.step = 1;
        this.saveProgress();
    }

    // "Already have a profile? Log in"
    handleHaveProfile() {
        this.errors = {};
        this.errorText = '';
        this.loginEmail = (this.form.email || '').trim();
        this.step = 0;
    }

    // Toasts don't display on LWR Experience sites, so always show the error
    // inline too; the toast still helps inside Lightning Experience.
    showError(title, error) {
        const msg = this.errorMessage(error);
        this.errorText = title + ': ' + msg;
        this.toast(title, msg, 'error');
    }

    errorMessage(error) {
        return error?.body?.message || error?.message || 'Unknown error';
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
