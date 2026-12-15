import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getOpenEvents from '@salesforce/apex/EventController.getOpenEvents';
import DM_SANS from '@salesforce/resourceUrl/DMSans';
import SPACE_GROTESK from '@salesforce/resourceUrl/SpaceGrotesk';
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
import { festivalsOn, nextFestival, festivalDate, sceneFor, FxPainter, unlockAudio, setSoundOn, sfx, REPLAY_PATH } from 'c/eventFx';

// Letters, digits and . _ % + - before the @; a real domain with a 2+ letter ending after it. Rejects stray
// characters such as a trailing backslash, which Salesforce would refuse at insert.
const EMAIL_PATTERN = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$/;

// What an email box keeps while someone types or pastes: characters an email can never contain are dropped, and
// only the first @ stays.
function cleanEmailText(raw) {
    let clean = String(raw || '').replace(/[^A-Za-z0-9._%+@-]/g, '');
    const at = clean.indexOf('@');
    if (at !== -1) clean = clean.slice(0, at + 1) + clean.slice(at + 1).replace(/@/g, '');
    return clean;
}

const EMPTY_FORM = {
    firstName: '',
    lastName: '',
    email: '',
    phone: '',
    jobTitle: '',
    qualification: '',
    accountType: '',   // 'Individual' or 'Company'
    company: '',
    yearsOfExperience: null
};

const MONTHS = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
const LOW_SEATS = 5;
// The number part of a price for the dashed tag on an event card: 1999 -> "1,999" (Indian grouping), 0 -> free, no price -> nothing.
function priceParts(price) {
    if (price === null || price === undefined) return { has: false, free: false, num: '' };
    const n = Number(price);
    if (n === 0) return { has: true, free: true, num: 'FREE' };
    return { has: true, free: false, num: n.toLocaleString('en-IN', { minimumFractionDigits: Number.isInteger(n) ? 0 : 2, maximumFractionDigits: 2 }) };
}
// The price of one ticket as text, in rupees: "Free", "₹499", "₹1,499" or "₹1,499.50". Empty when the event has no price, so nothing is shown.
function formatPrice(price) {
    if (price === null || price === undefined) return '';
    const n = Number(price);
    if (n === 0) return 'Free';
    return '₹' + n.toLocaleString('en-IN', { minimumFractionDigits: Number.isInteger(n) ? 0 : 2, maximumFractionDigits: 2 });
}
const MAX_SEATS_PER_TICKET = 5;   // same limit as RegistrationHandler
// which picture an event gets, from the hour it starts: morning, afternoon, evening or night
function timePart(d) {
    const hr = d ? d.getHours() : 17;
    return hr >= 5 && hr < 11 ? 'morning' : hr >= 11 && hr < 16 ? 'afternoon' : hr >= 16 && hr < 20 ? 'evening' : 'night';
}
// the greeting and the line shown over the event picture on a computer, for each time of day
const SCENE_WORDS = {
    morning: { greeting: 'Good morning', quote: 'The sun is up, and so are the ideas.' },
    afternoon: { greeting: 'Good afternoon', quote: 'Bring your curiosity. We\u2019ll bring the afternoon.' },
    evening: { greeting: 'Good evening', quote: 'Where the sun sets, the stories begin.' },
    night: { greeting: 'Tonight', quote: 'Under the stars, ideas shine brighter.' }
};
const TABLE_CENTER = 85;          // the round table on the seat step: its middle and how far the chairs sit from it, in px
const TABLE_RADIUS = 64;
const FORM_KEY = 'eventWizardForm';      // localStorage: the person's details, kept between visits
const EVENTS_KEY = 'eventWizardEvents';  // sessionStorage: last event list, shown instantly while fresh data loads
const EVENTS_MAX_AGE_MS = 10 * 60 * 1000;
const PROGRESS_KEY = 'eventWizardStep';  // sessionStorage: where they are in this visit
const VISIT_KEY = 'eventWizardVisit';    // sessionStorage: the pass earned by the first security check
const VISIT_MAX_AGE_MS = 55 * 60 * 1000; // the server pass lasts 60 minutes
const AUTH_KEY = 'eventWizardAuth';      // sessionStorage: the profile is verified for this visit (email and the code the server gave)
const PET_KEY = 'eventWizardPet';        // sessionStorage: the pet name typed during sign up, only until the profile is created
const PAY_KEY = 'eventWizardPay';        // sessionStorage: the event being paid for while the visitor is at Razorpay

// Screens: 0 = log in, 1 = your details (sign up starts here), 2 = your work, 3 = event page (landing), 4 = how many seats,
// 5 = result, 6 = my tickets. Nothing past the sign-up and log in screens opens until the profile is verified (authOk).
export default class RegistrationWizard extends LightningElement {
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
    petName = '';          // the pet name typed on the sign up screen (kept for this visit only)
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
    modalState = '';       // 'form' | 'busy' | 'done'
    modalError = '';
    interestResult = {};
    selectedDate = null;      // 'YYYY-MM-DD' or null for all dates
    statusFilter = 'all';
    timeFilter = 'all';
    helpOpen = false;         // the Help panel (answers and a message form)
    fCollapsed = false;       // phone: the home page is scrolled past the dates and filter buttons
    filtersOpen = true;       // phone and PC: the dates and filter buttons are shown (accordion open)
    eventsLoaded = false;
    // calendar popup: the month being shown (calMonthIdx is 0 to 11)
    calendarOpen = false;
    calYear = 0;
    calMonthIdx = 0;
    calSel = null;            // 'YYYY-MM-DD' of the day being previewed in the calendar (it is applied with the button)
    calWhich = 0;             // which festival is playing when a day has more than one
    calDir = 0;               // which way the month slides: -1, 0 or 1
    calLeave = null;          // the month that is sliding out: { y, m, dir }
    calFocusDay = 1;          // the day that takes the Tab stop and arrow keys
    calFocusPending = false;
    calSound = true;
    calFlip = false;          // April Fools' Day turns the calendar upside down for a moment
    calNight = false;         // a dark festival scene is showing, so the text turns light
    calScenes = [];           // card backgrounds; the older one stays underneath while the new one fades in
    calTouring = false;
    calTourId = 0;
    calPainter = null;
    calSceneSeq = 0;
    calTimers = [];
    calLeaveTimer = 0;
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
    confirming = false;      // true while we ask the server whether the visitor's payment arrived
    payLinkId = '';          // the Razorpay link the visitor came back from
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
                this.visitPass = 'open';   // check is off: the list loads straight away
            } else {
                const saved = this.readStore('session', VISIT_KEY);
                if (saved && saved.pass && Date.now() - saved.at < VISIT_MAX_AGE_MS) {
                    this.visitPass = saved.pass;
                }
            }
        }
    }

    get showGate() { return this.settingsLoaded && this.showTurnstile && !this.visitPass && this.step !== 5; }
    get showHome() { return this.step === 3 && this.authOk && this.settingsLoaded && !this.showGate; }
    get showLogin() { return this.step === 0 && !this.authOk && this.settingsLoaded && !this.showGate; }

    // the visitor passed the first check: trade the one-time token for the pass that unlocks the list
    async handleGateToken(event) {
        const token = event.detail.token;
        if (!token || this.gateBusy) return;
        this.gateBusy = true;
        this.gateError = '';
        try {
            const pass = await startVisit({ turnstileToken: token });
            this.store('session', VISIT_KEY, { pass, at: Date.now() });
            this.visitPass = pass;
        } catch (error) {
            this.gateError = this.errorMessage(error);
            const widget = this.template.querySelector('c-turnstile-check');
            if (widget) widget.reset();
        } finally {
            this.gateBusy = false;
        }
    }

    get showTurnstile() { return this.turnstileEnabled && !!this.turnstileSiteKey; }

    // The visit pass ran out (the server says so): go back to the entrance check, once. Returns true when that is
    // what the error was, so the caller does not also show it as a failure.
    passExpired(error) {
        if (!this.showTurnstile || !this.errorMessage(error).includes('security check')) return false;
        this.store('session', VISIT_KEY, null);
        this.store('session', EVENTS_KEY, null);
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
        this.syncCalFx();
        this.focusCalDay();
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
        this.disposeCalFx();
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
        const cached = this.readStore('session', EVENTS_KEY);
        if (cached && Array.isArray(cached.events) && Date.now() - cached.at < EVENTS_MAX_AGE_MS) {
            this.events = cached.events;
            this.eventsLoaded = true;
        }
        const saved = this.readStore('local', FORM_KEY);
        if (saved && typeof saved === 'object') {
            this.form = { ...EMPTY_FORM, ...saved };
            // Details saved before the Individual/Company question existed: a typed company means Company.
            if (!this.form.accountType && this.form.company && String(this.form.company).trim()) {
                this.form.accountType = 'Company';
            }
            this.restored = !!(saved.firstName || saved.email);
            this.flagSavedEmail();
        }
        const prog = this.readStore('session', PROGRESS_KEY);
        if (prog && prog.step >= 1 && prog.step <= 3) {
            // a refresh in the middle of a visit keeps the place and the chosen event
            this.step = prog.step;
            this.selectedEventId = prog.selectedEventId || undefined;
            this.cameFromForm = prog.cameFromForm !== false;
        }
        const auth = this.readStore('session', AUTH_KEY);
        if (auth && auth.token && auth.email && String(auth.email).toLowerCase() === (this.form.email || '').trim().toLowerCase()) {
            this.authOk = true;
            this.authToken = auth.token;
        }
        const petDraft = this.readStore('session', PET_KEY);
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
        const pay = this.readStore('session', PAY_KEY);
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
                this.store('session', PAY_KEY, null);
                // the seats left on the event page have changed
                if (this.wiredEventsResult) {
                    refreshApex(this.wiredEventsResult).catch(() => {});
                }
            }
        } catch (error) {
            this.result = { outcome: 'PENDING_PAYMENT', message: 'We could not check your payment just now. Please try again.' };
        } finally {
            this.confirming = false;
        }
    }

    // The Razorpay window says the visitor paid. The window's word is not trusted: the server asks Razorpay itself
    // (the same check as coming back from a payment link) and only then books the seats.
    handlePaid() {
        this.warning = '';
        this.errorText = '';
        const pay = this.readStore('session', PAY_KEY);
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
        this.store('session', PAY_KEY, null);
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
            this.countKey = '';   // a booking was just made: count again on the next page
            return;
        }
        if (!this.showNav || !this.hasProfile || !this.visitPass || this.showGate) return;
        const key = email.toLowerCase() + '|' + this.visitPass;
        if (key === this.countKey) return;
        this.countKey = key;
        findTickets({ email, visitPass: this.visitPass })
            .then((rows) => {
                const now = Date.now();
                this.upcomingCount = (rows || []).filter((t) => t.eventStatus !== 'Cancelled'
                    && t.eventStart && new Date(t.eventStart).getTime() >= now).length;
            })
            .catch(() => { this.upcomingCount = 0; });   // the badge is a nicety, never an error
    }

    handleTicketCount(event) {
        const d = event.detail || {};
        // only the visitor's own email counts, not another one typed into the page
        if (String(d.email || '').toLowerCase() === this.whoEmail.toLowerCase()) {
            this.upcomingCount = d.upcoming || 0;
        }
    }

    get ticketBadge() { return this.upcomingCount > 9 ? '9+' : String(this.upcomingCount); }
    get hasTicketBadge() { return this.upcomingCount > 0; }
    get ticketsNavLabel() { return this.upcomingCount > 0 ? 'My tickets, ' + this.upcomingCount + ' upcoming' : 'My tickets'; }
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
            const face = new FontFace('DM Sans', 'url(' + DM_SANS + ') format("woff2")', { weight: '400 800', style: 'normal' });
            face.load().then((f) => document.fonts.add(f)).catch(() => {});
            // Space Grotesk: only the numbers on the price tag; without it the tag falls back to DM Sans
            const tagFace = new FontFace('Space Grotesk', 'url(' + SPACE_GROTESK + ') format("woff2")', { weight: '300 700', style: 'normal' });
            tagFace.load().then((f) => document.fonts.add(f)).catch(() => {});
        } catch (e) {
            // keep the system font
        }
    }

    // Every detail the first two steps ask for is present and valid.
    isProfileComplete() {
        const f = this.form;
        const y = f.yearsOfExperience;
        return !!(f.firstName && f.firstName.trim() && f.lastName && f.lastName.trim()
            && f.email && EMAIL_PATTERN.test(f.email.trim())
            && f.jobTitle && f.qualification
            && (f.accountType === 'Individual' || (f.accountType === 'Company' && f.company && f.company.trim()))
            && y !== null && y !== undefined && !Number.isNaN(y) && y >= 0 && y <= 60);
    }

    get hasProfile() { return !!(this.form.firstName && this.form.email); }
    get whoName() { return ((this.form.firstName || '') + ' ' + (this.form.lastName || '')).trim(); }
    get whoFirstName() { return (this.form.firstName || '').trim(); }
    get whoEmail() { return (this.form.email || '').trim(); }
    // "Software Developer · BlueOrbit Systems", whichever of the two the visitor gave (no company for an individual)
    get whoRole() { return [this.form.jobTitle, this.isCompany ? this.form.company : ''].filter((t) => t && String(t).trim()).join(' · '); }

    // ---------- Individual or Company ----------
    get isIndividual() { return this.form.accountType === 'Individual'; }
    get isCompany() { return this.form.accountType === 'Company'; }
    get segIndividualClass() { return this.isIndividual ? 'seg-btn seg-on' : 'seg-btn'; }
    get segCompanyClass() { return this.isCompany ? 'seg-btn seg-on' : 'seg-btn'; }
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
    get profileMenuExpanded() { return this.profileMenuOpen ? 'true' : 'false'; }
    toggleProfileMenu() { this.profileMenuOpen = !this.profileMenuOpen; }
    closeProfileMenu() { this.profileMenuOpen = false; }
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

    // Storage can be blocked (private windows, strict settings), so every call is wrapped.
    store(kind, key, value) {
        try {
            const s = kind === 'local' ? window.localStorage : window.sessionStorage;
            if (value === null) {
                s.removeItem(key);
            } else {
                s.setItem(key, JSON.stringify(value));
            }
        } catch (e) {
            // ignore: the wizard still works, it just won't remember
        }
    }

    readStore(kind, key) {
        try {
            const s = kind === 'local' ? window.localStorage : window.sessionStorage;
            const raw = s.getItem(key);
            return raw ? JSON.parse(raw) : null;
        } catch (e) {
            return null;
        }
    }

    saveForm() {
        this.store('local', FORM_KEY, this.form);
    }

    saveProgress() {
        const inForm = this.step === 1 || this.step === 2;
        this.store('session', PROGRESS_KEY, {
            step: inForm ? this.step : 3,
            selectedEventId: inForm ? this.selectedEventId || null : null,
            cameFromForm: this.cameFromForm
        });
    }

    clearSaved() {
        this.store('local', FORM_KEY, null);
        this.store('session', PROGRESS_KEY, null);
    }

    @wire(getOpenEvents, { visitPass: '$visitPass' })
    wiredEvents(value) {
        this.wiredEventsResult = value;
        if (value.data) {
            this.events = value.data;
            this.eventsLoaded = true;
            this.store('session', EVENTS_KEY, { at: Date.now(), events: value.data });
        } else if (value.error) {
            if (this.passExpired(value.error)) {
                // the pass ran out (or was refused): the check is asked for again
            } else {
                this.showError('Could not load events', value.error);
            }
        }
    }
    // On the event-choosing step the page itself does not scroll: only the list of events does.
    get rootClass() { return this.step === 3 || this.step === 4 ? 'wiz fixed' : 'wiz'; }

    // The choices shown in the Qualification dropdown. Add or remove a line to change the list.
    get qualificationOptions() {
        return [
            '10th / High School',
            '12th / Higher Secondary',
            'Diploma',
            'B.Tech / B.E.',
            'BCA',
            'B.Sc',
            'B.Com',
            'BBA',
            'B.A.',
            'M.Tech / M.E.',
            'MCA',
            'M.Sc',
            'MBA',
            'PhD',
            'Other'
        ].map((t) => ({ label: t, value: t, selected: t === this.form.qualification }));
    }

    // The choices shown in the Job Title dropdown. Add or remove a line to change the list.
    get jobTitleOptions() {
        return [
            'Software Developer',
            'Salesforce Developer',
            'Salesforce Admin',
            'Business Analyst',
            'Data Analyst / Scientist',
            'QA / Test Engineer',
            'Project / Product Manager',
            'Team Lead / Manager',
            'Consultant',
            'Freelancer',
            'Other'
        ].map((t) => ({ label: t, value: t, selected: t === this.form.jobTitle }));
    }

    // ---------- steps ----------
    get isStep1() { return this.step === 1; }
    get isStep2() { return this.step === 2; }
    get isStep3() { return this.step === 3; }
    get isStep4() { return this.step === 4; }
    get isStep5() { return this.step === 5; }
    get isStep6() { return this.step === 6; }
    // My tickets waits for the security check like the event page, because the lookup needs the visit pass
    get showTickets() { return this.step === 6 && this.authOk && this.settingsLoaded && !this.showGate; }
    // the top menu shows on the event page and on My tickets
    get showNav() { return (this.step === 3 || this.step === 6) && this.authOk; }
    get eventsNavClass() { return this.step === 3 ? 'sw on' : 'sw'; }
    get ticketsNavClass() { return this.step === 6 ? 'sw on' : 'sw'; }
    get bottomEventsClass() { return this.step === 3 ? 'bbtn on' : 'bbtn'; }
    get bottomTicketsClass() { return this.step === 6 ? 'bbtn on' : 'bbtn'; }
    get bottomYouClass() { return this.profileMenuOpen ? 'bbtn on' : 'bbtn'; }
    // the bottom bar waits for the security check, like the pages it switches between
    get showBottomBar() { return this.showNav && this.settingsLoaded && !this.showGate; }
    get showIllustration() { return this.step === 1 || this.step === 2; }
    get footClass() { return this.step === 3 || this.step === 4 ? 'foot' : 'foot narrow'; }
    get showSides() { return (this.step === 1 || this.step === 2) && this.settingsLoaded && !this.showGate; }
    get showTrending() { return this.step === 3; }
    get layoutClass() { return this.showSides ? 'layout withsides' : this.step === 3 ? 'layout withright' : 'layout'; }
    get showEventBar() { return (this.step === 1 || this.step === 2 || this.step === 4) && !!this.selectedEvent; }

    // The event the visitor picked: a small strip on top of the booking screens, and a card beside the forms.
    get eventBar() {
        const e = this.selectedEvent;
        if (!e) return null;
        const d = e.startDate ? new Date(e.startDate) : null;
        const hue = this.hueOf(e.name);
        const left = e.seatsLeft || 0;
        const part = timePart(d);
        const words = SCENE_WORDS[part];
        return {
            greeting: words.greeting,
            quote: words.quote,
            isMorning: part === 'morning',
            isAfternoon: part === 'afternoon',
            isEvening: part === 'evening',
            isNight: part === 'night',
            name: e.name,
            tagline: e.tagline || '',
            when: d
                ? d.toLocaleDateString([], { day: '2-digit', month: 'short', year: 'numeric' }) + ', ' + d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
                : '',
            seats: e.state === 'OPEN'
                ? left + (left === 1 ? ' seat left' : ' seats left')
                : e.state === 'REQUEST' ? 'Full \u00B7 request a spot' : 'Full \u00B7 interest list',
            photoStyle: e.imageUrl
                ? 'background-image:url("' + String(e.imageUrl).replace(/"/g, '%22') + '")'
                : '',
            hasPhoto: !!e.imageUrl,
            initial: (e.name || '?').trim().charAt(0).toUpperCase(),
            bgClass: 'evcard ' + this.pastelOf(e.name),
            dotStyle: 'background:' + { open: '#2E8B57', almost: '#E0A100', approval: '#D9373A', interest: '#1E6BE6' }[this.statusOf(e)],
            // the banner on the seat step: the event in its own colour, with the description and a few facts
            bannerClass: 'sbanner ' + this.pastelOf(e.name),
            description: e.description || e.tagline || '',
            dateClass: 's3date ' + this.pastelOf(e.name),
            weekday: d ? d.toLocaleDateString([], { weekday: 'short' }).toUpperCase() : '',
            day: d ? String(d.getDate()).padStart(2, '0') : '--',
            mon: d ? MONTHS[d.getMonth()] : '',
            timeText: d ? d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) : '',
            // the three columns under the description: time, seats in total, price of one ticket
            seatsTotalText: e.maxSeats > 0 ? e.maxSeats + ' in total' : '',
            ticketText: formatPrice(e.ticketPrice),
            // an open event shows a ring (the share of seats still free) with the count inside; a full one shows a
            // SOLD OUT stamp (and says what can still be done)
            ringClass: 'sbring ' + this.statusOf(e),
            ringStyle: 'stroke-dasharray:94.25;stroke-dashoffset:'
                + (94.25 * (1 - (e.maxSeats > 0 ? Math.min(1, left / e.maxSeats) : 1))).toFixed(1),
            leftNum: String(left),
            leftWord: left === 1 ? 'seat left' : 'seats left',
            bookedText: e.maxSeats > 0 ? Math.max(0, e.maxSeats - left) + ' of ' + e.maxSeats + ' already booked' : '',
            soldOut: e.state !== 'OPEN',
            soldOutNote: e.state === 'REQUEST' ? 'Ask for a spot and a person will decide' : 'Join the interest list',
            statusChipClass: 'chip chip-' + this.statusOf(e)
        };
    }

    // "Change event": back to the event page. Nothing typed is lost.
    handleChangeEvent() {
        this.errors = {};
        this.errorText = '';
        this.addSeatsInfo = null;
        this.step = 3;
        this.saveProgress();
    }
    // "Trending": a hidden hype score (0 to 100, minus 5 if the event needs special approval) ranks the events that can still be joined; the top 4 are shown.
    //   booked   = people registered / total seats                (how much demand there is)
    //   urgency  = 1 / (1 + days left / 14)                       (1 today, 0.5 in two weeks, 0.2 in two months)
    //   score    = 100 * (0.6 * booked + 0.4 * urgency)
    // Events with empty seats always come before full ones that only take special requests. Ties go to the sooner event.
    get sideEvents() {
        const now = Date.now();
        return this.events
            // only events a visitor can actually do something with: seats left, or full but taking special requests
            .filter((e) => (e.seatsLeft || 0) > 0 || e.allowSpecial)
            .map((e) => {
                const max = e.maxSeats || 0;
                const left = e.seatsLeft || 0;
                const registered = Math.max(0, max - left);
                const booked = max > 0 ? Math.min(1, registered / max) : 0;
                const start = e.startDate ? new Date(e.startDate) : null;
                const days = start ? Math.max(0, (start.getTime() - now) / 86400000) : 999;
                const urgency = 1 / (1 + days / 14);
                // events that need approval are slightly less "sure things", so they lose 5 points
                const score = Math.round(100 * (0.6 * booked + 0.4 * urgency)) - (e.allowSpecial ? 5 : 0);
                const daysText = days < 1 ? 'today' : Math.round(days) === 1 ? '1 day left' : Math.round(days) + ' days left';
                return {
                    id: e.id,
                    name: e.name,
                    day: start ? String(start.getDate()).padStart(2, '0') : '--',
                    month: start ? MONTHS[start.getMonth()] : '',
                    start: start ? start.getTime() : 0,
                    score,
                    hasSeats: left > 0,
                    detail: (left > 0 ? left + (left === 1 ? ' seat left' : ' seats left') : 'Full · Request a spot') + ' · ' + daysText,
                    tag: left > 0 ? 'Seats available' : 'Needs approval',
                    tagClass: 'hype ' + (left > 0 ? 'hype-open' : 'hype-approval')
                };
            })
            // 1) events with empty seats first, 2) then full ones that take special requests; the score ranks within each group
            .sort((a, b) => Number(b.hasSeats) - Number(a.hasSeats) || b.score - a.score || a.start - b.start)
            .slice(0, 4);
    }
    get showProgress() { return this.step === 1 || this.step === 2 || this.step === 4; }
    get showFormBack() { return !(this.step === 1 && !this.authOk); }
    get emailLocked() { return this.authOk; }
    get isSigningUp() { return !this.authOk; }
    get signUpBtnLabel() { return this.signUpBusy ? 'Creating your profile...' : 'Create profile'; }
    get nextLabel() { return this.step === 2 && !this.authOk ? this.signUpBtnLabel : 'Next'; }
    get formTitle1() { return this.authOk ? 'Your details' : 'Create your profile'; }
    get formSub1() { return this.authOk ? 'Tell us who you are. It takes about a minute.' : 'Start with your pet\u2019s name, then tell us who you are. It takes about a minute.'; }
    get loginTitle() { return this.whoFirstName ? 'Welcome back, ' + this.whoFirstName : 'Log in'; }
    get loginBtnLabel() { return this.loginBusy ? 'Checking...' : 'Log in'; }
    get canGoBack() { return this.step === 1 || this.step === 2 || this.step === 4; }
    get canGoNext() { return this.step === 1 || this.step === 2; }
    get selectedEvent() { return this.events.find((e) => e.id === this.selectedEventId); }
    // Step 4: the visitor chooses how many seats (1 to 5, and never more than are left).
    get submitDisabled() { return this.isSubmitting || !this.selectedEventId; }
    get isRequest() { const e = this.selectedEvent; return !!e && e.state === 'REQUEST'; }
    // ---------- attendees (group booking) ----------
    // The other people on this booking besides the booker, added one page at a time with the arrows: each page is one
    // attendee. A new booking has one attendee for every seat but the booker's own. Seats added to a booking the
    // booker already has: every new seat is for someone else.
    get guestsNeeded() {
        const n = Number(this.seatQty) || 1;
        return Math.max(0, this.addSeatsInfo ? n : n - 1);
    }
    get hasGuests() { return this.guestsNeeded > 0; }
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
    // What is wrong with one attendee ('' when fine). The email must also differ from the booker's and from the
    // attendees before it.
    guestProblems(g, i) {
        const p = { firstName: '', lastName: '', email: '' };
        if (!(g.firstName || '').trim()) p.firstName = 'Enter first name.';
        if (!(g.lastName || '').trim()) p.lastName = 'Enter last name.';
        const e = (g.email || '').trim().toLowerCase();
        if (!e) {
            p.email = 'Enter an email.';
        } else if (!EMAIL_PATTERN.test(e)) {
            p.email = 'Enter a valid email address.';
        } else if (e === this.whoEmail.toLowerCase()) {
            p.email = 'That is your own email. Use the attendee\'s own.';
        } else if (this.guests.slice(0, i).some((o) => (o.email || '').trim().toLowerCase() === e)) {
            p.email = 'Already used for another attendee.';
        }
        return p;
    }
    guestHasProblems(g, i) {
        const p = this.guestProblems(g, i);
        return !!(p.firstName || p.lastName || p.email);
    }
    // "Attendee 2" ...: the booker is person 1 on a new booking; when seats are added the booker is already on the
    // booking, so the new attendees start at 1.
    guestNumber(i) { return i + (this.addSeatsInfo ? 1 : 2); }
    // everyone on this booking, the booker counted when it is a new booking
    get guestsTotal() { return this.guestsNeeded + (this.addSeatsInfo ? 0 : 1); }
    // The attendee on the open page, with the messages to show under each field. A field's message shows once the
    // person has left it, or after pressing the button with it wrong.
    get currentGuest() {
        const i = this.openGuest;
        const g = this.guests[i];
        if (!g || i < 0 || i >= this.guestsNeeded) return null;
        const p = this.guestProblems(g, i);
        const t = g.touched || {};
        const show = (f) => (this.guestsShowAll || t[f] ? p[f] : '');
        const cls = (f) => (show(f) ? 'input input-bad' : 'input');
        const title = 'Attendee ' + this.guestNumber(i);
        return {
            i,
            title,
            firstName: g.firstName, lastName: g.lastName, email: g.email, phone: g.phone,
            firstErr: show('firstName'), lastErr: show('lastName'), emailErr: show('email'),
            firstCls: cls('firstName'), lastCls: cls('lastName'), emailCls: cls('email'),
            firstLabel: title + ' first name',
            lastLabel: title + ' last name',
            emailLabel: title + ' email',
            phoneLabel: title + ' phone, optional'
        };
    }
    get pagerTitle() { return 'Attendee ' + this.guestNumber(this.openGuest) + ' of ' + this.guestsTotal; }
    get pagerSub() { return 'Each gets their own ticket by email'; }
    get prevDisabled() { return this.openGuest <= 0; }
    get nextDisabled() { return this.openGuest >= this.guestsNeeded - 1; }
    // one dot for each person on the booking: ticked when done, dark for the open page, grey when still to add
    get guestDots() {
        const out = [];
        if (!this.addSeatsInfo) {
            out.push({ key: 'you', i: -1, isYou: true, done: true, cur: false, num: 1, cls: 's3d ok', label: 'You, done' });
        }
        for (let i = 0; i < this.guestsNeeded; i++) {
            const g = this.guests[i];
            const bad = this.guestHasProblems(g, i);
            const cur = i === this.openGuest;
            const num = this.guestNumber(i);
            out.push({
                key: 'd' + i,
                i,
                isYou: false,
                done: !cur && !bad,
                cur,
                num,
                cls: 's3d' + (cur ? ' cur' : bad ? '' : ' ok'),
                label: 'Attendee ' + num + (cur ? ', open' : bad ? ', not added yet' : ', done')
            });
        }
        return out;
    }
    // the same people as the dots, seated round the table (desktop): a chair each, You first
    get guestChairs() {
        const dots = this.guestDots;
        const n = dots.length;
        return dots.map((d, idx) => {
            const a = (idx / n) * 2 * Math.PI - Math.PI / 2;
            const deg = Math.round((a * 180) / Math.PI + 90);
            const x = TABLE_CENTER + TABLE_RADIUS * Math.cos(a);
            const y = TABLE_CENTER + TABLE_RADIUS * Math.sin(a);
            return {
                key: 'c' + d.key,
                i: d.i,
                isYou: d.isYou,
                done: d.done && !d.isYou,
                num: d.num,
                cls: 's3ch' + (d.isYou ? ' me' : d.cur ? ' act' : d.done ? ' ok' : ''),
                style: 'left:' + x.toFixed(1) + 'px;top:' + y.toFixed(1) + 'px;transform:rotate(' + deg + 'deg)',
                innerStyle: 'transform:rotate(' + -deg + 'deg)',
                label: d.label
            };
        });
    }
    get guestsIncomplete() {
        if (!this.hasGuests) return false;
        return this.guests.slice(0, this.guestsNeeded).some((g, i) => this.guestHasProblems(g, i));
    }
    get guestsHint() {
        const n = this.guestsNeeded;
        return 'Fill in the name and email of ' + (n === 1 ? 'the other attendee' : 'all ' + n + ' other attendees') + ' to continue.';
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
    get seatWord() { return this.seatQty === 1 ? 'seat' : 'seats'; }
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
    get hasPriceLine() { const p = this.priceSummary; return !!p && p.showTotal; }
    get priceLineText() { const p = this.priceSummary; return p ? this.seatsText + ' \u00D7 ' + p.unit : ''; }
    get freeLineText() { return this.seatsText + (this.priceSummary ? ' \u00B7 Free' : ''); }
    // The main button. While an attendee still needs details it moves on to the next one; once every attendee is
    // complete the same button books the seats (or pays for them).
    get seatActionLabel() {
        return this.guestsIncomplete ? 'Next attendee' : this.seatSubmitLabel;
    }

    get seatStepTitle() { return 'Seats'; }
    get qtyHint() {
        return this.isRequest
            ? 'A person will decide on your request. Seats are given out when it is approved.'
            : 'Your seats are held as soon as you book.';
    }
    get seatsText() { return this.seatQty + (this.seatQty === 1 ? ' seat' : ' seats'); }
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
    get hasPriceSummary() { return !!this.priceSummary; }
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
    get noEvents() { return this.eventsLoaded && this.events.length === 0; }
    get loadingEvents() { return !this.eventsLoaded && this.events.length === 0; }
    get skeletons() { return [1, 2, 3, 4].map((n) => ({ n })); }
    get noMatches() { return this.events.length > 0 && this.cards.length === 0; }
    get whoInitial() { return (this.form.firstName || '?').trim().charAt(0).toUpperCase(); }
    get selectedIsFull() {
        const ev = this.events.find((e) => e.id === this.selectedEventId);
        return !!ev && ev.state === 'FULL';
    }

    get stepItems() {
        const all = [[1, 'Your details'], [2, 'Your work'], [4, 'Choose seats']];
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

    // ---------- event page: filters and cards ----------
    pastelOf(name) { return ['c-lav', 'c-mint', 'c-pink', 'c-but'][this.hueOf(name) % 4]; }

    dateKeyOf(e) {
        if (!e.startDate) return '';
        const d = new Date(e.startDate);
        return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
    }

    // lavender/mint/... tone, label and seat text for an event
    statusOf(e) {
        const left = e.seatsLeft || 0;
        if (e.state === 'OPEN') return left <= LOW_SEATS ? 'almost' : 'open';
        return e.state === 'REQUEST' ? 'approval' : 'interest';
    }

    // one chip per event date; the glass fills with water in proportion to how many events that day has
    get dateChips() {
        const byKey = {};
        const list = [];
        this.events.forEach((e) => {
            const key = this.dateKeyOf(e);
            if (!key) return;
            if (!byKey[key]) {
                const d = new Date(e.startDate);
                byKey[key] = { key, t: d.getTime(), y: d.getFullYear(), mi: d.getMonth(), dn: d.getDate(), mon: MONTHS[d.getMonth()], day: String(d.getDate()).padStart(2, '0'), n: 0 };
                list.push(byKey[key]);
            }
            byKey[key].n += 1;
        });
        // a full glass is the busiest day, but a few events never fill it to the brim
        const top = Math.max(4, ...list.map((c) => c.n));
        const fests = {};
        return list.sort((x, y) => x.t - y.t).map((c) => {
            const fk = c.y + '-' + c.mi;
            if (!fests[fk]) fests[fk] = festivalsOn(c.y, c.mi);
            const fl = fests[fk].get(c.dn) || [];
            const pct = Math.max(14, Math.min(100, Math.round((c.n / top) * 100)));
            const countText = c.n + (c.n === 1 ? ' event' : ' events');
            const festText = fl.map((f) => f.title).join(' and ');
            return {
                key: c.key,
                t: c.t,
                mon: c.mon,
                day: c.day,
                count: String(c.n),
                cls: 'dc' + (c.key === this.selectedDate ? ' on' : ''),
                wcls: 'wt ' + (pct <= 30 ? 'lv1' : pct <= 70 ? 'lv2' : 'lv3'),
                wstyle: 'height:' + pct + '%;--p:' + pct / 100,
                fest: fl.length > 0,
                tip: festText ? festText + ' - ' + countText : countText,
                aria: c.mon + ' ' + c.dn + ': ' + countText + (festText ? ', ' + festText : '')
            };
        });
    }
    // the calendar button shows today like a phone calendar icon
    get calWeekday() { return ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'][new Date().getDay()]; }
    get calDayNum() { return String(new Date().getDate()); }
    get allDateClass() { return 'dc dcall' + (this.selectedDate === null ? ' on' : ''); }
    get eventCountText() { return this.events.length + (this.events.length === 1 ? ' event' : ' events'); }

    get statusChips() {
        const inDate = this.events.filter((e) => !this.selectedDate || this.dateKeyOf(e) === this.selectedDate);
        const count = (fn) => inDate.filter(fn).length;
        const defs = [
            ['all', 'All', inDate.length],
            ['open', 'Seats available', count((e) => ['open', 'almost'].includes(this.statusOf(e)))],
            ['almost', 'Almost full', count((e) => this.statusOf(e) === 'almost')],
            ['approval', 'Needs approval', count((e) => this.statusOf(e) === 'approval')],
            ['interest', 'Interest list', count((e) => this.statusOf(e) === 'interest')]
        ];
        return defs.map(([key, label, n]) => ({
            key, label, count: n,
            isAll: key === 'all',
            isOpen: key === 'open',
            isAlmost: key === 'almost',
            isApproval: key === 'approval',
            isInterest: key === 'interest',
            cls: 'ch tm st st-' + key + (key === this.statusFilter ? ' on' : '')
        }));
    }

    // does this event pass the status chip that is on?
    statusMatch(e) {
        const s = this.statusOf(e);
        return this.statusFilter === 'all'
            || (this.statusFilter === 'open' ? s === 'open' || s === 'almost' : s === this.statusFilter);
    }

    // time-of-day chips: Morning / Afternoon / Evening / Night (same rule as the event picture)
    get timeChips() {
        const base = this.events
            .filter((e) => !this.selectedDate || this.dateKeyOf(e) === this.selectedDate)
            .filter((e) => this.statusMatch(e));
        const n = (k) => base.filter((e) => timePart(e.startDate ? new Date(e.startDate) : null) === k).length;
        const defs = [
            ['all', 'Any time', base.length, ''],
            ['morning', 'Morning', n('morning'), 'Before 11 AM'],
            ['afternoon', 'Afternoon', n('afternoon'), '11 AM to 4 PM'],
            ['evening', 'Evening', n('evening'), '4 PM to 8 PM'],
            ['night', 'Night', n('night'), 'After 8 PM']
        ];
        return defs.map(([key, label, count, hint]) => ({
            key, label, count, hint,
            isAll: key === 'all',
            isMorning: key === 'morning',
            isAfternoon: key === 'afternoon',
            isEvening: key === 'evening',
            isNight: key === 'night',
            cls: ['ch', 'tm', key === 'all' ? 'tm-any' : 'tm-' + key].concat(key === this.timeFilter ? ['on'] : []).join(' ')
        }));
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
    get hasEventDates() { return this.dateChips.length > 0; }
    get noCalendar() { return !this.hasEventDates; }

    // events per day, e.g. { '2026-12-12': 2 }
    get eventDayCounts() {
        const counts = {};
        this.events.forEach((e) => {
            const key = this.dateKeyOf(e);
            if (key) counts[key] = (counts[key] || 0) + 1;
        });
        return counts;
    }

    // earliest and latest month that has an event, as year * 12 + month, so the arrows stop there
    get calBounds() {
        const chips = this.dateChips;
        if (!chips.length) return null;
        const first = new Date(chips[0].t);
        const last = new Date(chips[chips.length - 1].t);
        return { min: first.getFullYear() * 12 + first.getMonth(), max: last.getFullYear() * 12 + last.getMonth() };
    }

    // the arrows run from the earliest month with an event (or this month) to a year ahead (or the last event month),
    // so festivals can be browsed too
    get calRange() {
        const now = new Date();
        const here = now.getFullYear() * 12 + now.getMonth();
        const b = this.calBounds;
        return { min: b ? Math.min(b.min, here) : here, max: Math.max(b ? b.max : here, here + 12) };
    }
    get calPrevDisabled() { return this.calYear * 12 + this.calMonthIdx <= this.calRange.min; }
    get calNextDisabled() { return this.calYear * 12 + this.calMonthIdx >= this.calRange.max; }
    get calWeekdays() {
        return ['S', 'M', 'T', 'W', 'T', 'F', 'S'].map((l, i) => ({ id: 'w' + i, label: l }));
    }
    get calSoundLabel() { return this.calSound ? 'Sound on' : 'Sound off'; }
    get calSoundPressed() { return this.calSound ? 'true' : 'false'; }
    get calReplayPath() { return REPLAY_PATH; }
    get calCardClass() { return 'calcard' + (this.calNight ? ' night' : ''); }
    get calBodyClass() { return 'calbody' + (this.calFlip ? ' flip' : ''); }
    get calTourLabel() { return this.calTouring ? 'Stop tour' : 'Tour the year'; }

    calKey(y, m, d) {
        const pad = (n) => String(n).padStart(2, '0');
        return y + '-' + pad(m + 1) + '-' + pad(d);
    }

    // the cells of one month: the empty ones before the 1st, then a button per day
    calBuildCells(y, m, anim, focus) {
        const counts = this.eventDayCounts;
        const fests = festivalsOn(y, m);
        const lead = new Date(y, m, 1).getDay();
        const days = new Date(y, m + 1, 0).getDate();
        const now = new Date();
        const todayKey = this.calKey(now.getFullYear(), now.getMonth(), now.getDate());
        const names = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
        const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
        const cells = [];
        for (let i = 0; i < lead; i++) cells.push({ id: 'b' + i, blank: true });
        for (let d = 1; d <= days; d++) {
            const key = this.calKey(y, m, d);
            const idx = lead + d - 1;
            const wd = new Date(y, m, d).getDay();
            const n = counts[key] || 0;
            const fl = fests.get(d) || [];
            const isSel = key === this.calSel;
            const dots = (n > 0 ? ['var(--blue)'] : []).concat(fl.map((f) => f.color)).slice(0, 3);
            const said = [];
            if (key === todayKey) said.push('today');
            if (fl.length) said.push(fl.map((f) => f.title).join(' and '));
            if (n) said.push(n + (n === 1 ? ' event' : ' events'));
            cells.push({
                id: key,
                key,
                blank: false,
                label: String(d),
                cls: 'cday' + (wd === 0 || wd === 6 ? ' we' : '') + (key === todayKey ? ' t' : '') + (isSel ? ' s' : '') + (anim ? ' dayin' : ''),
                style: anim ? 'animation-delay:' + (Math.floor(idx / 7) + (idx % 7)) * 14 + 'ms' : '',
                tabindex: d === focus ? '0' : '-1',
                aria: names[wd] + ' ' + d + ' ' + months[m] + ' ' + y + (said.length ? ', ' + said.join(', ') : ''),
                selected: isSel ? 'true' : 'false',
                hasDots: dots.length > 0,
                dots: dots.map((c, k) => ({ id: key + 'd' + k, style: 'background:' + (isSel && !this.calNight ? '#FFFFFF' : c) }))
            });
        }
        return cells;
    }

    // one month on screen, with the sliding black circle that sits on the picked day
    calWrap(id, cls, y, m, anim, focus) {
        const lead = new Date(y, m, 1).getDay();
        const p = this.calSelParts;
        let bubCls = 'bub none';
        let bubStyle = '';
        if (p && p.y === y && p.m === m) {
            const idx = lead + p.d - 1;
            const now = new Date();
            bubStyle = 'left:calc(' + (((idx % 7) + 0.5) / 7) * 100 + '% - var(--dsz) / 2);top:calc(var(--rowh) * ' + Math.floor(idx / 7) + ' + (var(--rowh) - var(--dsz)) / 2)';
            bubCls = 'bub' + (p.y === now.getFullYear() && p.m === now.getMonth() && p.d === now.getDate() ? ' today' : '');
        }
        return { id, cls, bubCls, bubStyle, cells: this.calBuildCells(y, m, anim, focus) };
    }

    // the month sliding out stays on screen for a moment while the new one slides in
    get calMonthWrap() {
        const out = [];
        const lv = this.calLeave;
        if (lv) out.push(this.calWrap('L' + lv.y + '-' + lv.m, 'calmonth ' + (lv.dir > 0 ? 'outleft' : 'outright'), lv.y, lv.m, false, 0));
        const enter = this.calDir === 0 ? '' : this.calDir > 0 ? ' inright' : ' inleft';
        out.push(this.calWrap('C' + this.calYear + '-' + this.calMonthIdx, 'calmonth' + enter, this.calYear, this.calMonthIdx, this.calDir !== 0, this.calFocusDay));
        return out;
    }

    // the month name and year, swapping with a small slide
    get calTitleWrap() {
        const name = (y, m) => new Date(y, m, 1).toLocaleDateString([], { month: 'long' });
        const out = [];
        const lv = this.calLeave;
        if (lv) out.push({ id: 'L' + lv.y + '-' + lv.m, cls: 'calh ' + (lv.dir > 0 ? 'hoverup' : 'hoverdown'), month: name(lv.y, lv.m), year: String(lv.y) });
        out.push({
            id: 'C' + this.calYear + '-' + this.calMonthIdx,
            cls: 'calh' + (this.calDir === 0 ? '' : this.calDir > 0 ? ' hinup' : ' hindown'),
            month: name(this.calYear, this.calMonthIdx),
            year: String(this.calYear)
        });
        return out;
    }

    get calTodayCls() {
        const now = new Date();
        const away = this.calYear !== now.getFullYear() || this.calMonthIdx !== now.getMonth() || this.calSel !== this.calKey(now.getFullYear(), now.getMonth(), now.getDate());
        return 'caltoday' + (away ? '' : ' off');
    }

    // ----- the panel under the grid: the day being previewed -----
    get calSelParts() {
        if (!this.calSel) return null;
        const [y, m, d] = this.calSel.split('-').map(Number);
        return { y, m: m - 1, d };
    }
    get calSelList() {
        const p = this.calSelParts;
        return p ? festivalsOn(p.y, p.m).get(p.d) || [] : [];
    }
    get calMoment() {
        const l = this.calSelList;
        return l.length ? l[this.calWhich % l.length] : null;
    }
    get calHasSel() { return !!this.calSel; }
    get calPanelWrap() { return [{ id: (this.calSel || 'none') + ':' + this.calWhich }]; }
    get calSelDay() { return this.calSelParts ? String(this.calSelParts.d) : ''; }
    get calSelDayStyle() { return this.calMoment ? 'color:' + this.calMoment.color : ''; }
    get calSelSub() {
        const p = this.calSelParts;
        if (!p) return '';
        const names = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
        const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
        return names[new Date(p.y, p.m, p.d).getDay()] + ', ' + months[p.m] + ' ' + p.y;
    }
    get calMomentExtra() { return this.calSelList.length > 1 ? '+' + (this.calSelList.length - 1) : ''; }
    get calMomentIconStyle() { return this.calMoment ? 'color:' + this.calMoment.color : ''; }
    get calSelEventCount() { return this.calSel ? this.eventDayCounts[this.calSel] || 0 : 0; }
    get calSelHasEvents() { return this.calSelEventCount > 0; }
    get calSelEventsText() {
        const n = this.calSelEventCount;
        return n ? n + (n === 1 ? ' event on this day' : ' events on this day') : 'No events on this day';
    }
    get calShowLabel() {
        const n = this.calSelEventCount;
        return 'Show ' + n + (n === 1 ? ' event' : ' events');
    }
    // when no festival falls on the day, say which one is next
    get calNextText() {
        const now = new Date();
        const p = this.calSelParts || { y: now.getFullYear(), m: now.getMonth(), d: now.getDate() };
        const nf = nextFestival(p.y, p.m, p.d);
        if (!nf) return 'Nothing planned';
        return nf.title + ' ' + (nf.days === 1 ? 'tomorrow' : 'in ' + nf.days + ' days');
    }

    // ----- under the card: the festivals of the month on screen -----
    get calChips() {
        const list = festivalsOn(this.calYear, this.calMonthIdx);
        const out = [];
        Array.from(list.keys()).sort((a, b) => a - b).forEach((d) => {
            list.get(d).forEach((f, i) => {
                // each chip wears the scene of its festival: the same sky, glow or colour the calendar card turns into
                const sc = sceneFor(f);
                const on = this.calKey(this.calYear, this.calMonthIdx, d) === this.calSel;
                out.push({
                    id: d + ':' + i,
                    day: String(d),
                    title: f.title,
                    cls: 'calchip' + (sc && sc.night ? ' dark' : '') + (on ? ' on' : ''),
                    style: 'background:' + (sc ? sc.bg : 'linear-gradient(180deg, #FFFFFF 0%, #F1F1F3 100%)'),
                    iconStyle: 'color:' + f.color,
                    paths: f.paths
                });
            });
        });
        return out;
    }
    get calNoChips() { return this.calChips.length === 0; }

    openCalendar() {
        // start on the month of the picked date, else the month of the first upcoming event, else this month
        const chips = this.dateChips;
        const now = new Date();
        const start = this.selectedDate ? new Date(this.selectedDate + 'T00:00:00') : chips.length ? new Date(chips[0].t) : now;
        this.calYear = start.getFullYear();
        this.calMonthIdx = start.getMonth();
        const here = this.calYear === now.getFullYear() && this.calMonthIdx === now.getMonth();
        this.calSel = this.selectedDate || (here ? this.calKey(now.getFullYear(), now.getMonth(), now.getDate()) : null);
        this.calFocusDay = this.calSel ? Number(this.calSel.slice(8)) : 1;
        this.calWhich = 0;
        this.calDir = 0;
        this.calLeave = null;
        this.calFlip = false;
        this.calNight = false;
        this.calScenes = [];
        this.calTouring = false;
        try { this.calSound = window.localStorage.getItem('eventFxSound') !== 'off'; } catch (e) { this.calSound = true; }
        setSoundOn(this.calSound);
        this.calendarOpen = true;
        this.applyCalScene();
    }

    closeCalendar() { this.calendarOpen = false; }

    // the canvases only exist while the popup is open: make the painter when they appear, drop it when they go
    syncCalFx() {
        if (this.calendarOpen && !this.calPainter) {
            const front = this.template.querySelector('.calfront');
            const back = this.template.querySelector('.calback');
            const host = this.template.querySelector('.calcard');
            if (front && back && host) {
                this.calPainter = new FxPainter(front, back, host, (on) => { this.calFlip = on; });
            }
        } else if (!this.calendarOpen && this.calPainter) {
            this.disposeCalFx();
        }
    }

    disposeCalFx() {
        if (this.calPainter) {
            this.calPainter.dispose();
            this.calPainter = null;
        }
        this.calTourId += 1;
        this.calTouring = false;
        clearTimeout(this.calLeaveTimer);
        this.calLeave = null;
        this.calTimers.forEach((t) => clearTimeout(t));
        this.calTimers = [];
    }

    // after the arrow keys move, put the cursor on the new day once it has been drawn
    focusCalDay() {
        if (!this.calFocusPending) return;
        this.calFocusPending = false;
        const key = this.calKey(this.calYear, this.calMonthIdx, this.calFocusDay);
        const btn = this.template.querySelector('.cday[data-key="' + key + '"]');
        if (btn) btn.focus();
    }

    // change the card background to match the festival on the picked day; the old one fades out underneath
    applyCalScene() {
        const mo = this.calMoment;
        const sc = mo ? sceneFor(mo) : null;
        this.calNight = !!(sc && sc.night);
        const base = sc ? sc.key : 'none';
        const last = this.calScenes[this.calScenes.length - 1];
        if (last && last.base === base) return;
        if (!last && !sc) return;
        this.calSceneSeq += 1;
        const entry = { id: 's' + this.calSceneSeq, base, style: 'background:' + (sc ? sc.bg : '#FFFFFF') };
        this.calScenes = this.calScenes.slice(-1).concat([entry]);
        this.calTimers.push(setTimeout(() => { this.calScenes = this.calScenes.slice(-1); }, 1000));
    }

    // where on the card a festival should burst from: the middle of a day's button
    calOrigin(el) {
        const host = this.template.querySelector('.calcard');
        if (!el || !host) return [null, null];
        const a = host.getBoundingClientRect();
        const b = el.getBoundingClientRect();
        return [b.left - a.left + b.width / 2, b.top - a.top + b.height / 2];
    }

    // slide to another month (dir is 1 for later, -1 for earlier)
    calGoto(y, m, dir) {
        clearTimeout(this.calLeaveTimer);
        this.calLeave = { y: this.calYear, m: this.calMonthIdx, dir };
        this.calDir = dir;
        this.calYear = y;
        this.calMonthIdx = m;
        this.calFocusDay = Math.min(this.calFocusDay, new Date(y, m + 1, 0).getDate());
        this.calLeaveTimer = setTimeout(() => { this.calLeave = null; }, 320);
    }

    // any tap on the card stops the tour and wakes the sound
    handleCalCardDown() {
        unlockAudio();
        this.calTourId += 1;
        this.calTouring = false;
    }

    handleCalPrev() {
        if (this.calPrevDisabled) return;
        sfx.tick({ freq: 1300, gain: 0.015 });
        const t = new Date(this.calYear, this.calMonthIdx - 1, 1);
        this.calGoto(t.getFullYear(), t.getMonth(), -1);
    }

    handleCalNext() {
        if (this.calNextDisabled) return;
        sfx.tick({ freq: 1300, gain: 0.015 });
        const t = new Date(this.calYear, this.calMonthIdx + 1, 1);
        this.calGoto(t.getFullYear(), t.getMonth(), 1);
    }

    // choose a day: it gets the black circle, the panel tells about it, and a festival celebrates
    calSelectKey(key, celebrate, el) {
        this.calSel = key;
        this.calWhich = 0;
        this.calFocusDay = Number(key.slice(8));
        this.applyCalScene();
        if (!this.calPainter) return;
        const mo = this.calMoment;
        if (mo && celebrate) {
            const [ox, oy] = this.calOrigin(el);
            this.calPainter.play(mo, ox, oy);
        } else if (!mo) {
            this.calPainter.stop();
            sfx.tick({ freq: 1500, gain: 0.02 });
        }
    }

    handleCalDay(event) {
        const key = event.currentTarget.dataset.key;
        if (!key) return;
        this.calSelectKey(key, true, event.currentTarget);
    }

    handleCalChip(event) {
        const key = this.calKey(this.calYear, this.calMonthIdx, Number(event.currentTarget.dataset.day));
        this.calSelectKey(key, true, this.template.querySelector('.cday[data-key="' + key + '"]'));
    }

    // arrow keys move through the days; they carry on into the next or previous month
    handleCalKey(event) {
        const cur = event.target && event.target.dataset ? event.target.dataset.key : null;
        if (!cur) return;
        const deltas = { ArrowLeft: -1, ArrowRight: 1, ArrowUp: -7, ArrowDown: 7 };
        const delta = deltas[event.key];
        if (delta === undefined) {
            if (event.key === 'Escape' && this.calPainter) this.calPainter.stop();
            return;
        }
        event.preventDefault();
        this.handleCalCardDown();
        const [y, m, d] = cur.split('-').map(Number);
        const t = new Date(y, m - 1, d + delta);
        if (t.getFullYear() !== this.calYear || t.getMonth() !== this.calMonthIdx) {
            const idx = t.getFullYear() * 12 + t.getMonth();
            if (idx < this.calRange.min || idx > this.calRange.max) return;
            this.calGoto(t.getFullYear(), t.getMonth(), delta > 0 ? 1 : -1);
        }
        this.calFocusDay = t.getDate();
        this.calFocusPending = true;
    }

    handleCalToday() {
        const now = new Date();
        const diff = (now.getFullYear() - this.calYear) * 12 + (now.getMonth() - this.calMonthIdx);
        if (diff) this.calGoto(now.getFullYear(), now.getMonth(), diff > 0 ? 1 : -1);
        this.calSelectKey(this.calKey(now.getFullYear(), now.getMonth(), now.getDate()), false, null);
        if (!this.calMoment && this.calPainter) this.calPainter.stop();
    }

    // the round arrow: play the day's festival again (or move on to the next one when there are two)
    handleCalReplay() {
        const list = this.calSelList;
        if (!list.length || !this.calPainter) return;
        this.calWhich = list.length > 1 ? (this.calWhich + 1) % list.length : this.calWhich;
        this.applyCalScene();
        const [ox, oy] = this.calOrigin(this.template.querySelector('.cday.s'));
        this.calPainter.play(list[this.calWhich % list.length], ox, oy);
    }

    handleCalSound() {
        this.calSound = !this.calSound;
        setSoundOn(this.calSound);
        try { window.localStorage.setItem('eventFxSound', this.calSound ? 'on' : 'off'); } catch (e) { /* storage blocked: the choice just is not remembered */ }
        if (this.calSound) {
            unlockAudio();
            this.calTimers.push(setTimeout(() => sfx.note(880, { dur: 0.4, gain: 0.05, bell: 0.6 }), 60));
        }
    }

    // a little tour of the year: it visits ten festivals one after the other until stopped
    async handleCalTour() {
        if (this.calTouring) {
            this.calTourId += 1;
            this.calTouring = false;
            return;
        }
        unlockAudio();
        this.calTourId += 1;
        const id = this.calTourId;
        this.calTouring = true;
        const wait = (ms) => new Promise((resolve) => { setTimeout(resolve, ms); });
        const alive = () => id === this.calTourId && this.calendarOpen;
        const y0 = new Date().getFullYear();
        const stops = [['Christmas Day', y0, 6500], ['New Year\'s Eve', y0, 7000], ['Lunar New Year', y0 + 1, 5500], ['Holi', y0 + 1, 4500],
            ['Eid al-Fitr', y0 + 1, 5500], ['Easter', y0 + 1, 5000], ['Songkran', y0 + 1, 4500], ['Mid-Autumn Festival', y0 + 1, 5500],
            ['Diwali', y0 + 1, 6000], ['Hanukkah begins', y0 + 1, 5500]];
        const tour = [];
        stops.forEach(([name, y, dwell]) => {
            const md = festivalDate(name, y);
            if (md) tour.push([y, md[0], md[1], dwell]);
        });
        let i = 0;
        while (alive() && tour.length) {
            const [ty, tm, td, dwell] = tour[i % tour.length];
            for (;;) {
                if (!alive()) return;
                const diff = (ty - this.calYear) * 12 + (tm - this.calMonthIdx);
                if (diff === 0) break;
                const step = diff > 0 ? 1 : -1;
                const t = new Date(this.calYear, this.calMonthIdx + step, 1);
                this.calGoto(t.getFullYear(), t.getMonth(), step);
                await wait(Math.abs(diff) > 2 ? 240 : 420);
            }
            await wait(550);
            if (!alive()) return;
            const key = this.calKey(ty, tm, td);
            this.calSelectKey(key, true, this.template.querySelector('.cday[data-key="' + key + '"]'));
            await wait(dwell);
            i += 1;
        }
    }

    // apply the previewed day: show only that day's events and close the calendar
    handleCalShow() {
        if (!this.calSel || !this.calSelHasEvents) return;
        this.selectedDate = this.calSel;
        this.scrollChipIntoView = true;
        this.calendarOpen = false;
    }

    handleCalAll() {
        this.selectedDate = null;
        this.calendarOpen = false;
    }

    get cards() {
        const q = this.query.trim().toLowerCase();
        return this.events
            .filter((e) => !this.selectedDate || this.dateKeyOf(e) === this.selectedDate)
            .filter((e) => this.statusMatch(e))
            .filter((e) => this.timeFilter === 'all' || timePart(e.startDate ? new Date(e.startDate) : null) === this.timeFilter)
            .filter((e) => !q || (e.name || '').toLowerCase().includes(q) || (e.tagline || '').toLowerCase().includes(q))
            .map((e) => {
                const d = e.startDate ? new Date(e.startDate) : null;
                const left = e.seatsLeft || 0;
                const s = this.statusOf(e);
                const hue = this.hueOf(e.name);
                const photoStyle = e.imageUrl
                    ? 'background-image:url("' + String(e.imageUrl).replace(/"/g, '%22') + '")'
                : '';
                const dot = { open: '#2E8B57', almost: '#E0A100', approval: '#D9373A', interest: '#1E6BE6' }[s];
                const seatText = s === 'open' || s === 'almost'
                    ? (s === 'almost' ? 'Only ' : '') + left + (left === 1 ? ' seat left' : ' seats left')
                    : s === 'approval' ? 'Full · request a spot' : 'Full · interest list';
                return {
                    id: e.id,
                    name: e.name,
                    tagline: e.tagline || '',
                    day: d ? String(d.getDate()).padStart(2, '0') : '--',
                    mon: d ? MONTHS[d.getMonth()] : '',
                    pillText: d ? String(d.getDate()).padStart(2, '0') + ' ' + MONTHS[d.getMonth()] + ' · ' + d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) : '',
                    // the ticket stub on the left of the card
                    weekday: d ? d.toLocaleDateString([], { weekday: 'short' }).toUpperCase() : '',
                    timeText: d ? d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) : '',
                    stateLabel: { open: 'Open', almost: 'Almost full', approval: 'Needs approval', interest: 'Full' }[s],
                    seatText,
                    hasPrice: priceParts(e.ticketPrice).has,
                    priceFree: priceParts(e.ticketPrice).free,
                    priceNotFree: priceParts(e.ticketPrice).has && !priceParts(e.ticketPrice).free,
                    priceNum: priceParts(e.ticketPrice).num,
                    // the dashed price tag in the top right corner; dimmed on events that are full
                    priceCls: 'ptag' + (priceParts(e.ticketPrice).free ? ' free' : '') + (s === 'approval' || s === 'interest' ? ' dim' : ''),
                    // bottom left of the card: a stamp (OPEN green, ALMOST FULL amber, SOLD OUT red) with one line under it:
                    // the seats left, or what can still be done on a full event, and a Details link
                    statusClass: 'bstat ' + s,
                    stampText: s === 'approval' || s === 'interest' ? 'SOLD OUT' : s === 'almost' ? 'ALMOST FULL' : 'OPEN',
                    stampClass: 'sbstamp bstamp ' + s,
                    noteText: s === 'approval' ? 'You can ask for a spot'
                        : s === 'interest' ? 'Join the interest list'
                        : s === 'almost' ? 'Only ' + left + (left === 1 ? ' seat left' : ' seats left')
                        : left + (left === 1 ? ' seat left' : ' seats left'),
                    chipTitle: seatText,
                    ctaLabel: { open: 'Book now', almost: 'Book now', approval: 'Request a spot', interest: 'Join the list' }[s],
                    dotStyle: 'background:' + dot,
                    photoStyle,
                    hasPhoto: !!e.imageUrl,
                    initial: (e.name || '?').trim().charAt(0).toUpperCase(),
                    cssClass: 'b2 ' + this.pastelOf(e.name) + (e.imageUrl ? ' hasimg' : '') + (priceParts(e.ticketPrice).has ? ' priced' : '') + (e.id === this.selectedEventId ? ' sel' : '')
                };
            });
    }

    hueOf(name) {
        let n = 0;
        const s = name || '';
        for (let i = 0; i < s.length; i++) {
            n = (n * 31 + s.charCodeAt(i)) % 360;
        }
        return n;
    }

    // Event details popup
    get detailsEvent() {
        const e = this.events.find((x) => x.id === this.detailsId);
        if (!e) return null;
        const d = e.startDate ? new Date(e.startDate) : null;
        const s = this.statusOf(e);
        const left = e.seatsLeft || 0;
        const price = priceParts(e.ticketPrice);
        const part = timePart(d);
        return {
            isMorning: part === 'morning',
            isAfternoon: part === 'afternoon',
            isEvening: part === 'evening',
            isNight: part === 'night',
            id: e.id,
            ctaLabel: { open: 'Book now', almost: 'Book now', approval: 'Request a spot', interest: 'Join the list' }[s],
            name: e.name,
            // the tagline is only a shorter version of the description, so one text is shown
            description: e.description || e.tagline || 'No description has been added for this event yet.',
            // "WED \u00B7 9 DEC 2026 \u00B7 10:00 AM" above the title
            whenLine: d
                ? [d.toLocaleDateString([], { weekday: 'short' }), d.toLocaleDateString([], { day: 'numeric', month: 'short', year: 'numeric' }),
                    d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })].join(' \u00B7 ').toUpperCase()
                : '',
            heroClass: 'dhero ' + this.pastelOf(e.name) + (price.has ? ' priced' : ''),
            hasPrice: price.has,
            priceFree: price.free,
            priceNotFree: price.has && !price.free,
            priceNum: price.num,
            // a full event shows the SOLD OUT stamp; an open one shows how many seats are left
            soldOut: e.state !== 'OPEN',
            chipClass: 'chip chip-' + s,
            seats: left + (left === 1 ? ' seat left' : ' seats left'),
            note: e.state === 'OPEN'
                ? (e.maxSeats > 0 ? left + ' of ' + e.maxSeats + ' seats left. ' : '') + 'Your seats are held as soon as you book.'
                : e.state === 'REQUEST'
                    ? 'This event is full, but you can ask for a spot. A person will decide on your request.'
                    : 'This event is full. Join the interest list and we will email you if a seat opens up.',
            noteClass: 'dnote ' + (e.state === 'OPEN' ? 'open' : e.state === 'REQUEST' ? 'req' : 'int'),
            hasPhoto: !!e.imageUrl,
            photoStyle: e.imageUrl
                ? 'background-image:url("' + String(e.imageUrl).replace(/"/g, '%22') + '")'
                : ''
        };
    }
    get hasDetails() { return !!this.detailsId; }
    openDetails(event) {
        event.stopPropagation();
        this.detailsId = event.currentTarget.dataset.id;
    }
    closeDetails() { this.detailsId = null; }
    // the pinned button on the details sheet: close it and start the booking for that event
    handleDetailsAction(event) {
        const id = event.currentTarget.dataset.id;
        this.detailsId = null;
        return this.handleSelect({ currentTarget: { dataset: { id } } });
    }
    stopClick(event) { event.stopPropagation(); }

    // ---------- result screen ----------
    get resultKind() {
        const o = this.result.outcome;
        if (o === 'BOOKED') return 'booked';
        if (o === 'PENDING') return 'pending';
        if (o === 'FULL') return 'interest';
        if (o === 'PENDING_PAYMENT') return 'waiting';
        if (o === 'NOT_PAID' || o === 'REFUND' || o === 'SOLD_OUT') return 'failed';
        return 'info';
    }
    get resultClass() { return 'result ' + this.resultKind; }
    // "Check again" shows when we came back from Razorpay and the payment has not arrived yet
    get canRecheck() { return this.resultKind === 'waiting' && !!this.payLinkId; }
    // seats were added to an earlier booking: the answer says how many the visitor holds in all
    get hasGuestNames() { return Array.isArray(this.result.guestNames) && this.result.guestNames.length > 0; }
    get hasMoreSeats() { return Number(this.result.totalSeats) > Number(this.result.seatCount); }
    get resultIcon() {
        return { booked: '✓', pending: '⏱', waiting: '⏱', failed: '!', interest: '🔔', info: 'i' }[this.resultKind];
    }
    get resultTitle() {
        return {
            booked: "You're booked!",
            pending: 'Request sent',
            interest: "You're on the interest list",
            waiting: 'Waiting for your payment',
            failed: 'Not booked',
            info: 'Already done'
        }[this.resultKind];
    }
    get resultSub() {
        return {
            booked: this.hasMoreSeats
                ? 'Your extra seats are booked. You now hold ' + this.result.totalSeats + ' seats for this event.'
                : 'A confirmation email is on its way.',
            pending: "The event is full, so a person will decide. We'll email you.",
            interest: "We'll tell you if a seat opens up.",
            waiting: this.result.message,
            failed: this.result.message,
            info: this.result.message
        }[this.resultKind];
    }
    get resultRows() {
        const rows = [];
        const ev = this.resultEvent;
        if (ev) {
            rows.push({ k: 'Event', v: ev.name });
            if (ev.startDate) {
                const d = new Date(ev.startDate);
                rows.push({
                    k: 'When',
                    v: d.toLocaleDateString([], { day: '2-digit', month: 'short', year: 'numeric' }) + ', ' +
                        d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
                });
            }
        }
        const kind = this.resultKind;
        if (kind === 'booked' && this.result.registrationName) {
            rows.push({ k: 'Reference', v: this.result.registrationName });
            if (this.result.seatCount) rows.push({ k: this.hasMoreSeats ? 'Seats added' : 'Seats', v: String(this.result.seatCount) });
            if (this.hasMoreSeats) rows.push({ k: 'All your seats', v: String(this.result.totalSeats) });
            if (this.hasGuestNames) rows.push({ k: 'Other attendees', v: this.result.guestNames.join(', ') });
            if (this.result.totalPrice) rows.push({ k: 'Total', v: formatPrice(this.result.totalPrice) });
        } else if (kind === 'pending') {
            if (this.result.seatCount) rows.push({ k: 'Seats asked', v: String(this.result.seatCount) });
            if (this.hasGuestNames) rows.push({ k: 'Other attendees', v: this.result.guestNames.join(', ') });
            if (this.result.totalPrice) rows.push({ k: 'Total if approved', v: formatPrice(this.result.totalPrice) });
            rows.push({ k: 'Status', v: 'Waiting for a decision' });
        } else if (kind === 'interest') {
            rows.push({ k: 'Status', v: 'Interested' });
        }
        return rows;
    }

    // ---------- ticket (result) ----------
    get ticketClass() {
        return 'ticket ' + { booked: 't-mint', pending: 't-but', waiting: 't-but', failed: 't-pink', interest: 't-lav', info: 't-pink' }[this.resultKind];
    }
    get ticketName() { return this.resultEvent ? this.resultEvent.name : ''; }
    get ticketRows() { return this.resultRows.filter((r) => !['Event', 'Reference'].includes(r.k)); }
    get ticketRef() { return this.result.registrationName || (this.resultKind === 'interest' ? 'On the list' : '\u2014'); }
    get ticketNote() {
        return {
            booked: 'Show this at the door. A confirmation email is on its way.',
            pending: 'We will email you as soon as a person has decided.',
            interest: 'We will email you if a seat opens up.',
            waiting: 'Payments can take a minute to show up. If you have paid, press Check again.',
            failed: '',
            info: ''
        }[this.resultKind];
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
            this.errors = { ...this.errors, email: this.emailError(v) };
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

    // '' when the address is fine, otherwise the message to show under the field
    emailError(value) {
        const e = (value || '').trim();
        if (!e) return 'Enter your email.';
        return EMAIL_PATTERN.test(e) ? '' : 'Enter a valid email address.';
    }

    get srchCls() { return 'srch' + (this.query ? ' has' : ''); }
    get srchClsPc() { return this.srchCls + ' srch-pc'; }
    get srchClsM() { return this.srchCls + ' srch-m'; }

    handleOpenHelp() {
        this.profileMenuOpen = false;
        this.helpOpen = true;
    }

    handleCloseHelp() { this.helpOpen = false; }

    // ---------- phone: the whole home page scrolls, so the dates and filter buttons are pushed up at the speed of the finger ----------
    get homeCls() { return 'home' + (this.fCollapsed ? ' fk' : ''); }
    get filterCount() {
        return (this.selectedDate !== null ? 1 : 0) + (this.statusFilter !== 'all' ? 1 : 0) + (this.timeFilter !== 'all' ? 1 : 0);
    }
    get filtersLabel() { return this.filterCount > 0 ? 'Filters \u00B7 ' + this.filterCount : 'Filters'; }

    handleHomeScroll(event) {
        if (typeof window === 'undefined' || !window.matchMedia || !window.matchMedia('(max-width: 640px)').matches) {
            return;
        }
        // once the buttons have mostly gone (or, with the panel hidden, once the Filters bar has), the search
        // shows a Filters button instead of the calendar
        const folded = event.currentTarget.scrollTop > (this.filtersOpen ? 110 : 40);
        if (folded !== this.fCollapsed) { this.fCollapsed = folded; }
    }

    // Filters button in the search bar (phone, after scrolling): open the panel if it is hidden, then glide back up to it
    toggleFilters(event) {
        this.filtersOpen = true;
        const home = this.template.querySelector('.home');
        if (home && home.scrollTo) { home.scrollTo({ top: 0, behavior: 'smooth' }); }
        if (event && event.currentTarget) { event.currentTarget.blur(); }
    }

    // ---------- accordion: hide or show the dates and filter buttons (PC and phone) ----------
    toggleFilterPanel() {
        this.filtersOpen = !this.filtersOpen;
    }
    get filtersExpanded() { return this.filtersOpen ? 'true' : 'false'; }
    get ftogCls() { return 'ftog' + (this.filtersOpen ? ' open' : '') + (this.filterCount > 0 ? ' active' : ''); }
    get fpanelCls() { return 'fpanel' + (this.filtersOpen ? '' : ' shut'); }

    // what is picked, in a few words, so it can still be read while the panel is hidden
    get filterSummary() {
        // reads like the hint in a search box, so it is natural to tap it to filter
        if (this.filterCount === 0) { return this.filtersOpen ? 'Hide filters' : 'Filter by date, status or time'; }
        const parts = [];
        if (this.selectedDate !== null) {
            const d = this.dateChips.find((c) => c.key === this.selectedDate);
            parts.push(d ? d.mon + ' ' + Number(d.day) : this.selectedDate);
        }
        if (this.statusFilter !== 'all') {
            const s = this.statusChips.find((c) => c.key === this.statusFilter);
            if (s) { parts.push(s.label); }
        }
        if (this.timeFilter !== 'all') {
            const t = this.timeChips.find((c) => c.key === this.timeFilter);
            if (t) { parts.push(t.label); }
        }
        return parts.join(' · ');
    }

    // Clear next to the Filters bar: resets the date, status and time buttons (the search text stays)
    handleClearChipFilters() {
        this.selectedDate = null;
        this.statusFilter = 'all';
        this.timeFilter = 'all';
    }

    // status line under the filters (PC): how many events are showing, and a way to reset
    get listCount() { return this.cards.length; }
    get totalCount() { return this.events.length; }
    get eventWord() { return this.events.length === 1 ? 'event' : 'events'; }
    get showStatusLine() { return !this.loadingEvents && this.events.length > 0; }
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
    get showInterest() { return !!this.interestEventId; }
    get modalIsForm() { return this.modalState === 'form'; }
    get modalIsBusy() { return this.modalState === 'busy'; }
    get modalIsDone() { return this.modalState === 'done'; }
    get interestEvent() {
        const e = this.events.find((x) => x.id === this.interestEventId);
        if (!e) return { name: '', when: '' };
        const d = e.startDate ? new Date(e.startDate) : null;
        return {
            name: e.name,
            when: d ? d.toLocaleDateString([], { day: '2-digit', month: 'short', year: 'numeric' }) + ', ' + d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) : ''
        };
    }
    get modalTitle() {
        if (this.modalIsDone) return this.interestResult.outcome === 'ALREADY' ? "You're already on the list" : "You're on the interest list";
        return 'Join the interest list';
    }
    get modalMessage() {
        if (this.interestResult.outcome === 'ALREADY') return this.interestResult.message;
        return "This event is full. We'll email you if a seat opens up.";
    }

    // the same rules as the two form steps, checked together
    validateProfile() {
        const f = this.form;
        const errors = {};
        if (!f.firstName || !f.firstName.trim()) errors.firstName = 'Enter your first name.';
        if (!f.lastName || !f.lastName.trim()) errors.lastName = 'Enter your last name.';
        if (!f.email || !f.email.trim()) {
            errors.email = 'Enter your email.';
        } else if (!EMAIL_PATTERN.test(f.email.trim())) {
            errors.email = 'Enter a valid email address.';
        }
        if (!f.jobTitle) errors.jobTitle = 'Select your job title.';
        if (!f.qualification) errors.qualification = 'Select your qualification.';
        if (f.accountType !== 'Individual' && f.accountType !== 'Company') {
            errors.accountType = 'Choose Individual or Company.';
        } else if (f.accountType === 'Company' && (!f.company || !f.company.trim())) {
            errors.company = 'Enter your company.';
        }
        const y = f.yearsOfExperience;
        if (y === null || y === undefined || Number.isNaN(y)) {
            errors.yearsOfExperience = 'Enter your years of experience.';
        } else if (y < 0 || y > 60) {
            errors.yearsOfExperience = 'Enter a number from 0 to 60.';
        }
        this.errors = errors;
        return Object.keys(errors).length === 0;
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
            const res = await registerCandidate({ input: { ...this.form, eventId: this.interestEventId, visitPass: this.visitPass } });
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
        const f = this.form;
        const errors = {};
        if (this.step === 1) {
            if (!this.authOk && !this.petNameValid(this.petName)) errors.petName = 'Enter your pet\u2019s name (at least 2 letters or numbers).';
            if (!f.firstName || !f.firstName.trim()) errors.firstName = 'Enter your first name.';
            if (!f.lastName || !f.lastName.trim()) errors.lastName = 'Enter your last name.';
            if (!f.email || !f.email.trim()) {
                errors.email = 'Enter your email.';
            } else if (!EMAIL_PATTERN.test(f.email.trim())) {
                errors.email = 'Enter a valid email address.';
            }
        } else if (this.step === 2) {
            if (!f.jobTitle) errors.jobTitle = 'Select your job title.';
            if (!f.qualification) errors.qualification = 'Select your qualification.';
            if (f.accountType !== 'Individual' && f.accountType !== 'Company') {
                errors.accountType = 'Choose Individual or Company.';
            } else if (f.accountType === 'Company' && (!f.company || !f.company.trim())) {
                errors.company = 'Enter your company.';
            }
            const y = f.yearsOfExperience;
            if (y === null || y === undefined || Number.isNaN(y)) {
                errors.yearsOfExperience = 'Enter your years of experience.';
            } else if (y < 0 || y > 60) {
                errors.yearsOfExperience = 'Enter a number from 0 to 60.';
            }
        }
        this.errors = errors;
        return Object.keys(errors).length === 0;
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
                this.step = 3;   // no event picked yet (they came here from "Edit details")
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
    handleSeatPick(event) { this.setSeats(Number(event.currentTarget.dataset.k)); }
    setSeats(n) {
        const q = Math.max(1, Math.min(n, this.seatCap));
        if (q === this.seatQty) return;
        this.seatQty = q;
        this.ensureGuests();
        this.clampGuestPage();
    }

    // Guest email boxes: wrong characters are dropped as the person types or pastes, like the booker's own box.
    handleGuestInput(event) {
        const clean = cleanEmailText(event.target.value);
        if (clean !== event.target.value) event.target.value = clean;
        this.setGuest(Number(event.target.dataset.i), 'email', clean, false);
    }
    handleGuestChange(event) {
        const { i, f } = event.target.dataset;
        const v = f === 'email' ? cleanEmailText(event.target.value) : event.target.value || '';
        this.setGuest(Number(i), f, v, true);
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
    handleGuestKey(event) {
        if (event.key !== 'Enter' || !event.target.dataset || event.target.dataset.i === undefined) return;
        event.preventDefault();
        const { i, f } = event.target.dataset;
        this.setGuest(Number(i), f, f === 'email' ? cleanEmailText(event.target.value) : event.target.value || '', true);
        this.handleAttendeeNext();
    }
    // The arrows and dots move between attendees; nothing typed is lost.
    handleGuestPrev() { this.openGuest = Math.max(0, this.openGuest - 1); }
    handleGuestNext() { this.openGuest = Math.min(this.guestsNeeded - 1, this.openGuest + 1); }
    handleGuestDot(event) {
        const i = Number(event.currentTarget.dataset.i);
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
            const el = this.template.querySelector('.s3form input');
            if (el) el.focus();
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
                this.store('session', PAY_KEY, { event: chosen || null, at: Date.now() });
                this.payLinkId = start.orderId;   // what the server checks with Razorpay once the window says "paid"
                checkout.open({
                    key: start.keyId,
                    orderId: start.orderId,
                    amountPaise: start.amountPaise,
                    description: start.description,
                    name: start.payerName,
                    email: start.payerEmail
                });
                return;   // the payment window is now open on this page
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
    get hasAddAsk() { return !!this.addSeatsAsk; }
    // The booker's own seat is already on the booking, so the attendees typed so far are the new seats. With no
    // attendee typed (one seat) it is one more seat, whose person is filled in next.
    get askNewSeats() { return Math.max(1, (Number(this.seatQty) || 1) - 1); }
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
        const lead = this.seatQty > 1
            ? 'Add ' + (k === 1 ? 'the attendee' : 'the ' + k + ' attendees') + ' you filled in to this booking as ' + seats + '.'
            : 'Add ' + seats + ' to this booking? You will enter that person\'s details next.';
        const tail = this.payNow
            ? ' You only pay for the extra seats.'
            : this.isRequest ? ' A person will decide on the extra seats.' : '';
        return lead + tail;
    }
    get askPrice() {
        const p = this.priceSummary;
        if (!p || !p.showTotal || this.isRequest) return '';
        const e = this.selectedEvent;
        return formatPrice(Number(e.ticketPrice) * this.askNewSeats);
    }
    get askButton() { return (this.isRequest ? 'Ask for ' : 'Add ') + this.askNewSeats + (this.askNewSeats === 1 ? ' more seat' : ' more seats'); }
    handleAskCancel() { this.addSeatsAsk = null; }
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
        this.store('session', AUTH_KEY, null);
        this.store('session', PET_KEY, null);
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
        this.store('session', PET_KEY, this.petName);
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
            const res = await signUpProfile({ email, petName: this.petName, details: JSON.stringify(this.form), visitPass: this.visitPass });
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
        this.store('session', AUTH_KEY, { email, token });
        this.store('session', PET_KEY, null);
        this.saveForm();
    }

    // Edited details go to the server too (with the code from this visit's log in). A failure is not shown:
    // the details are kept on this device, and the next log in simply brings back the last version the server has.
    syncProfile() {
        if (!this.authOk || !this.authToken) return;
        saveProfileDetails({ email: (this.form.email || '').trim(), token: this.authToken, details: JSON.stringify(this.form), visitPass: this.visitPass })
            .catch(() => {});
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
            try { details = JSON.parse(res.details || '{}'); } catch (e) { details = {}; }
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
