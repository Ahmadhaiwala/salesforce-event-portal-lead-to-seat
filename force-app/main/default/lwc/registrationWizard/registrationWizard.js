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

// Letters, digits and . _ % + - before the @; a real domain with a 2+ letter ending after it. Rejects stray
// characters such as a trailing backslash, which Salesforce would refuse at insert.
const EMAIL_PATTERN = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$/;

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
const FORM_KEY = 'eventWizardForm';      // localStorage: the person's details, kept between visits
const EVENTS_KEY = 'eventWizardEvents';  // sessionStorage: last event list, shown instantly while fresh data loads
const EVENTS_MAX_AGE_MS = 10 * 60 * 1000;
const PROGRESS_KEY = 'eventWizardStep';  // sessionStorage: where they are in this visit
const VISIT_KEY = 'eventWizardVisit';    // sessionStorage: the pass earned by the first security check
const VISIT_MAX_AGE_MS = 55 * 60 * 1000; // the server pass lasts 60 minutes
const PAY_KEY = 'eventWizardPay';        // sessionStorage: the event being paid for while the visitor is at Razorpay

// Screens: 3 = event page (landing), 1 = your details, 2 = your work, 4 = how many seats, 5 = result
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
    // seat step (4): just a number of seats, no seat is picked
    seatQty = 1;
    detailsId = null;
    // interest-list popup
    interestEventId = null;
    modalState = '';       // 'form' | 'busy' | 'done'
    modalError = '';
    interestResult = {};
    selectedDate = null;      // 'YYYY-MM-DD' or null for all dates
    statusFilter = 'all';
    eventsLoaded = false;
    // calendar popup: the month being shown (calMonthIdx is 0 to 11)
    calendarOpen = false;
    calYear = 0;
    calMonthIdx = 0;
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
    get showHome() { return this.step === 3 && this.settingsLoaded && !this.showGate; }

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
        this.step = 3;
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
        }
        const prog = this.readStore('session', PROGRESS_KEY);
        if (prog && prog.step >= 1 && prog.step <= 3) {
            // a refresh in the middle of a visit keeps the place and the chosen event
            this.step = prog.step;
            this.selectedEventId = prog.selectedEventId || undefined;
            this.cameFromForm = prog.cameFromForm !== false;
        }
        this.checkReturnFromPayment();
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
    get bottomEventsClass() { return this.step === 3 ? 'bbtn on' : 'bbtn'; }
    get bottomTicketsClass() { return this.step === 6 ? 'bbtn on' : 'bbtn'; }
    get bottomYouClass() { return this.profileMenuOpen ? 'bbtn on' : 'bbtn'; }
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
    get showTickets() { return this.step === 6 && this.settingsLoaded && !this.showGate; }
    // the top menu shows on the event page and on My tickets
    get showNav() { return this.step === 3 || this.step === 6; }
    // the bottom bar waits for the security check, like the pages it switches between
    get showBottomBar() { return this.showNav && this.settingsLoaded && !this.showGate; }
    get eventsNavClass() { return this.step === 3 ? 'sw on' : 'sw'; }
    get ticketsNavClass() { return this.step === 6 ? 'sw on' : 'sw'; }
    get showIllustration() { return this.step === 1 || this.step === 2; }
    get footClass() { return this.step === 3 || this.step === 4 ? 'foot' : 'foot narrow'; }
    get showSides() { return this.step === 1 || this.step === 2; }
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
        return {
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
    get canGoBack() { return this.step === 1 || this.step === 2 || this.step === 4; }
    get canGoNext() { return this.step === 1 || this.step === 2; }
    get selectedEvent() { return this.events.find((e) => e.id === this.selectedEventId); }
    // Step 4: the visitor chooses how many seats (1 to 5, and never more than are left).
    get submitDisabled() { return this.isSubmitting || !this.selectedEventId; }
    get isRequest() { const e = this.selectedEvent; return !!e && e.state === 'REQUEST'; }
    // One chair card for each of 1 to 5. On an open event the cards above the seats left are greyed out and cannot be picked.
    get qtyOptions() {
        const e = this.selectedEvent;
        const cap = e && e.state === 'OPEN' ? e.seatsLeft || 0 : MAX_SEATS_PER_TICKET;
        const out = [];
        for (let n = 1; n <= MAX_SEATS_PER_TICKET; n++) {
            const off = n > cap;
            out.push({
                n,
                disabled: off,
                title: off ? 'Only ' + cap + ' left' : n + (n === 1 ? ' seat' : ' seats'),
                // every chair up to the chosen number is filled: picking 3 fills chairs 1, 2 and 3
                cls: 'qc' + (n <= this.seatQty ? ' on' : '') + (off ? ' off' : '')
            });
        }
        return out;
    }
    get seatStepTitle() { return 'How many seats?'; }
    get seatStepSub() {
        return this.isRequest
            ? 'This event is full. Tell us how many seats you would like to ask for (up to ' + MAX_SEATS_PER_TICKET + ').'
            : 'Choose how many seats to book (up to ' + MAX_SEATS_PER_TICKET + ').';
    }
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
    get summaryTitle() { return this.seatsText; }
    get summaryLabel() { return this.addSeatsInfo ? 'MORE SEATS' : this.isRequest ? 'YOUR REQUEST' : 'YOUR BOOKING'; }
    // the live line under the chairs: "2 seats · ₹2,998 if approved"
    get seatLineText() {
        const p = this.priceSummary;
        return p && p.showTotal ? ' \u00B7 ' + p.total + (this.isRequest ? ' if approved' : ' in total') : '';
    }
    get hintClass() { return 'sbhint ' + (this.isRequest ? 'req' : 'open'); }
    get pickedList() { return [this.seatsText + (this.isRequest ? ' requested' : '')]; }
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
        return [[1, 'Your details'], [2, 'Your work'], [4, 'Choose seats']].map(([stepNo, label], i) => {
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

    get dateChips() {
        const seen = {};
        const list = [];
        this.events.forEach((e) => {
            const key = this.dateKeyOf(e);
            if (key && !seen[key]) {
                seen[key] = true;
                const d = new Date(e.startDate);
                list.push({ key, t: d.getTime(), mon: MONTHS[d.getMonth()], day: String(d.getDate()).padStart(2, '0') });
            }
        });
        return list.sort((x, y) => x.t - y.t).map((c) => ({ ...c, cls: 'dc' + (c.key === this.selectedDate ? ' on' : '') }));
    }
    get allDateClass() { return 'dc' + (this.selectedDate === null ? ' on' : ''); }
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
        return defs.map(([key, label, n]) => ({ key, label, count: n, cls: 'ch' + (key === this.statusFilter ? ' on' : '') }));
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

    get calTitle() {
        return new Date(this.calYear, this.calMonthIdx, 1).toLocaleDateString([], { month: 'long', year: 'numeric' });
    }
    get calPrevDisabled() {
        const b = this.calBounds;
        return !b || this.calYear * 12 + this.calMonthIdx <= b.min;
    }
    get calNextDisabled() {
        const b = this.calBounds;
        return !b || this.calYear * 12 + this.calMonthIdx >= b.max;
    }
    get calWeekdays() {
        return ['S', 'M', 'T', 'W', 'T', 'F', 'S'].map((l, i) => ({ id: 'w' + i, label: l }));
    }

    // the grid for the month on screen: empty cells before the 1st, then one cell per day
    get calCells() {
        const counts = this.eventDayCounts;
        const pad = (n) => String(n).padStart(2, '0');
        const lead = new Date(this.calYear, this.calMonthIdx, 1).getDay();
        const days = new Date(this.calYear, this.calMonthIdx + 1, 0).getDate();
        const now = new Date();
        const todayKey = now.getFullYear() + '-' + pad(now.getMonth() + 1) + '-' + pad(now.getDate());
        const cells = [];
        for (let i = 0; i < lead; i++) {
            cells.push({ id: 'b' + i, key: '', label: '', cls: 'cd blank', disabled: true, hidden: 'true', tabindex: '-1', title: '', multi: false, hasEvents: false, count: 0 });
        }
        for (let d = 1; d <= days; d++) {
            const key = this.calYear + '-' + pad(this.calMonthIdx + 1) + '-' + pad(d);
            const n = counts[key] || 0;
            cells.push({
                id: key,
                key,
                label: String(d),
                count: n,
                hasEvents: n > 0,
                multi: n > 1,
                disabled: n === 0,
                hidden: null,
                tabindex: n === 0 ? '-1' : '0',
                title: n === 0 ? 'No events' : n + (n === 1 ? ' event' : ' events'),
                cls: 'cd' + (n > 0 ? ' has' : ' off') + (key === this.selectedDate ? ' on' : '') + (key === todayKey ? ' today' : '')
            });
        }
        return cells;
    }

    openCalendar() {
        // start on the month of the picked date, else the month of the first upcoming event, else this month
        const chips = this.dateChips;
        const start = this.selectedDate ? new Date(this.selectedDate + 'T00:00:00') : chips.length ? new Date(chips[0].t) : new Date();
        this.calYear = start.getFullYear();
        this.calMonthIdx = start.getMonth();
        this.calendarOpen = true;
    }

    closeCalendar() { this.calendarOpen = false; }

    handleCalPrev() {
        if (this.calPrevDisabled) return;
        if (this.calMonthIdx === 0) {
            this.calMonthIdx = 11;
            this.calYear -= 1;
        } else {
            this.calMonthIdx -= 1;
        }
    }

    handleCalNext() {
        if (this.calNextDisabled) return;
        if (this.calMonthIdx === 11) {
            this.calMonthIdx = 0;
            this.calYear += 1;
        } else {
            this.calMonthIdx += 1;
        }
    }

    // a date with events was clicked: show only that day's events and close the calendar
    handleCalPick(event) {
        const key = event.currentTarget.dataset.key;
        if (!key) return;
        this.selectedDate = key;
        this.scrollChipIntoView = true;
        this.calendarOpen = false;
    }

    handleCalAll() {
        this.selectedDate = null;
        this.calendarOpen = false;
    }

    // ---------- the banner at the top: what is on this week ----------
    // Events in the next 7 days, soonest first. When nothing is on this week it shows the next few events instead.
    get weekEvents() {
        const limit = Date.now() + 7 * 24 * 60 * 60 * 1000;
        return this.upcomingEvents.filter((x) => x.t <= limit);
    }
    get upcomingEvents() {
        return this.events
            .filter((e) => e.startDate)
            .map((e) => ({ e, t: new Date(e.startDate).getTime() }))
            .sort((a, b) => a.t - b.t);
    }
    get agendaIsWeek() { return this.weekEvents.length > 0; }
    get showAgenda() { return this.upcomingEvents.length > 0; }
    get agendaTag() { return this.agendaIsWeek ? 'THIS WEEK' : 'COMING UP'; }
    // "Hi <name>, here is what is on": the name is its own span so the banner can colour it
    get agendaName() { return (this.form.firstName || '').trim(); }
    get agendaRest() {
        const what = this.agendaIsWeek ? 'here is what is on' : 'here is what is coming up';
        return this.agendaName ? what : what.charAt(0).toUpperCase() + what.slice(1);
    }
    get agendaSub() {
        if (this.agendaIsWeek) {
            const n = this.weekEvents.length;
            return n + (n === 1 ? ' event' : ' events') + ' in the next 7 days';
        }
        const n = Math.min(3, this.upcomingEvents.length);
        return 'The next ' + (n === 1 ? 'event' : n + ' events');
    }
    // the three rows: day, event name and time, tinted like the event's own card
    get agenda() {
        const list = (this.agendaIsWeek ? this.weekEvents : this.upcomingEvents).slice(0, 3);
        return list.map(({ e }) => {
            const d = new Date(e.startDate);
            return {
                id: e.id,
                dateKey: this.dateKeyOf(e),
                day: d.toLocaleDateString([], { weekday: 'short' }) + ' ' + d.getDate(),
                name: e.name,
                time: d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }),
                dotCls: 'agd ' + this.pastelOf(e.name)
            };
        });
    }
    // Phone: a swipe row with the next three events you can still book (the soonest of all when everything is full).
    // The first one is warm sun, the others take the pastel of their own card.
    activeNext = 0;
    get nextCards() {
        const live = this.upcomingEvents.filter((x) => x.t >= Date.now() - 60 * 60 * 1000);
        const bookable = live.filter(({ e }) => { const s = this.statusOf(e); return s === 'open' || s === 'almost'; });
        const startOfDay = (x) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
        return (bookable.length ? bookable : live).slice(0, 3).map(({ e, t }, i) => {
            const d = new Date(e.startDate);
            const s = this.statusOf(e);
            const days = Math.round((startOfDay(d) - startOfDay(new Date())) / 86400000);
            const price = priceParts(e.ticketPrice);
            const time = d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
            return {
                id: e.id,
                name: e.name,
                day: String(d.getDate()).padStart(2, '0'),
                mon: MONTHS[d.getMonth()],
                tag: t < Date.now() ? 'Happening now' : days <= 0 ? 'Today' : days === 1 ? 'Tomorrow' : 'In ' + days + ' days',
                sub: time + (price.has ? ' · ' + (price.free ? 'FREE' : '₹' + price.num) : ''),
                ctaLabel: { open: 'Book', almost: 'Book', approval: 'Request', interest: 'Join' }[s],
                cssClass: 'nx ' + (i === 0 ? 'nxs' : this.pastelOf(e.name))
            };
        });
    }
    get hasNext() { return this.nextCards.length > 0; }
    get nextRowClass() { return 'nxc' + (this.nextCards.length < 2 ? ' one' : ''); }
    get nextDots() { return this.nextCards.map((c, i) => ({ id: c.id, cssClass: i === this.activeNext ? 'on' : '' })); }
    get hasNextDots() { return this.nextCards.length > 1; }
    handleNextScroll(event) {
        const row = event.currentTarget;
        const first = row.firstElementChild;
        if (!first) return;
        const step = first.getBoundingClientRect().width + 8;
        const i = Math.max(0, Math.min(this.nextCards.length - 1, Math.round(row.scrollLeft / step)));
        if (i !== this.activeNext) this.activeNext = i;
    }
    // "Hi Ahmad, search events": the phone has no greeting line, so the name goes into the search box
    get searchPlaceholder() {
        const phone = typeof window !== 'undefined' && window.matchMedia && window.matchMedia('(max-width: 640px)').matches;
        return phone && this.agendaName ? 'Hi ' + this.agendaName + ', search events' : 'Search events';
    }

    // the timeline spreads its points evenly, so it needs to know how many there are (1 to 3)
    get agendaCount() { return Math.max(1, this.agenda.length); }
    get agendaListClass() { return 'agl' + (this.agenda.length < 2 ? ' one' : ''); }
    get agendaListStyle() { return '--n:' + this.agendaCount; }

    // a row was clicked: show that day's events below
    handleAgenda(event) {
        const key = event.currentTarget.dataset.key;
        if (!key) return;
        this.selectedDate = key;
        this.scrollChipIntoView = true;
    }

    get cards() {
        const q = this.query.trim().toLowerCase();
        return this.events
            .filter((e) => !this.selectedDate || this.dateKeyOf(e) === this.selectedDate)
            .filter((e) => {
                const s = this.statusOf(e);
                return this.statusFilter === 'all'
                    || (this.statusFilter === 'open' ? s === 'open' || s === 'almost' : s === this.statusFilter);
            })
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
        return {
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
            if (this.result.totalPrice) rows.push({ k: 'Total', v: formatPrice(this.result.totalPrice) });
        } else if (kind === 'pending') {
            if (this.result.seatCount) rows.push({ k: 'Seats asked', v: String(this.result.seatCount) });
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

    // '' when the address is fine, otherwise the message to show under the field
    emailError(value) {
        const e = (value || '').trim();
        if (!e) return 'Enter your email.';
        return EMAIL_PATTERN.test(e) ? '' : 'Enter a valid email address.';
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
            if (this.isProfileComplete()) {
                await this.submitInterest();
            } else {
                this.modalState = 'form';
            }
            return;
        }
        this.selectedEventId = id;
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
        this.step = 4;
        this.saveProgress();
    }

    handleQty(event) {
        this.seatQty = Number(event.currentTarget.dataset.n);
    }

    async handleSubmit() {
        if (!this.selectedEventId) return;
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
            }
            if (this.payNow) {
                // Pay first, then book: the server makes the order and the Razorpay window opens right here on the page.
                const start = await startPayment({ input });
                if (start && start.alreadyRegistered) {
                    // they already hold seats: offer to add more instead of failing
                    this.offerMoreSeats(start.existingSeats, start.registrationRef);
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
                this.offerMoreSeats(res.existingSeats, res.registrationName);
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

    // The visitor already holds seats for this event: stay on the seat step and offer to add more.
    offerMoreSeats(existing, ref) {
        this.addSeatsInfo = { existing: Number(existing) || 1, ref: ref || '' };
        this.seatQty = 1;
        this.errorText = '';
    }

    get addNoteTitle() {
        const i = this.addSeatsInfo;
        if (!i) return '';
        return 'You already have ' + i.existing + (i.existing === 1 ? ' seat' : ' seats') + ' for this event' + (i.ref ? ' (' + i.ref + ')' : '') + '.';
    }
    get addNoteSub() {
        return this.payNow
            ? 'Choose how many more seats to add. You only pay for the extra seats.'
            : this.isRequest
                ? 'Choose how many more seats to ask for. A person will decide on the extra seats.'
                : 'Choose how many more seats to add.';
    }

    // "Register for another event": keep the person's details and go straight back to choosing an event.
    handleRegisterAnother() {
        this.selectedEventId = null;
        this.warning = '';
        this.errorText = '';
        this.result = {};
        this.resultEvent = null;
        this.query = '';
        this.step = 3;
        this.saveProgress();
    }

    // "Not you? Start over": clear everything and begin again from the first screen.
    handleReset() {
        this.profileMenuOpen = false;
        this.clearSaved();
        this.restored = false;
        this.form = { ...EMPTY_FORM };
        this.errors = {};
        this.selectedEventId = null;
        this.warning = '';
        this.errorText = '';
        this.result = {};
        this.resultEvent = null;
        this.query = '';
        this.cameFromForm = true;
        this.step = 3;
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
