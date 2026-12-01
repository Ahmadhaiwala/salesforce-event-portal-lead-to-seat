import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getOpenEvents from '@salesforce/apex/EventController.getOpenEvents';
import getSeatMap from '@salesforce/apex/EventController.getSeatMap';
import DM_SANS from '@salesforce/resourceUrl/DMSans';
import registerCandidate from '@salesforce/apex/RegistrationHandler.registerCandidate';

const EMPTY_FORM = {
    firstName: '',
    lastName: '',
    email: '',
    phone: '',
    jobTitle: '',
    qualification: '',
    company: '',
    yearsOfExperience: null
};

const MONTHS = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
const LOW_SEATS = 5;
const FORM_KEY = 'eventWizardForm';      // localStorage: the person's details, kept between visits
const EVENTS_KEY = 'eventWizardEvents';  // sessionStorage: last event list, shown instantly while fresh data loads
const EVENTS_MAX_AGE_MS = 10 * 60 * 1000;
const PROGRESS_KEY = 'eventWizardStep';  // sessionStorage: where they are in this visit

// Screens: 3 = event page (landing), 1 = your details, 2 = your work, 4 = seats / confirm, 5 = result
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
    // seat step (4)
    seatMap = null;
    seatMapLoading = false;
    selectedSeatIds = [];
    seatQty = 1;
    seatNotice = '';
    detailsId = null;
    // interest-list popup
    interestEventId = null;
    modalState = '';       // 'form' | 'busy' | 'done'
    modalError = '';
    interestResult = {};
    selectedDate = null;      // 'YYYY-MM-DD' or null for all dates
    statusFilter = 'all';
    eventsLoaded = false;


    renderedCallback() {
        this.fitToWindow();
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
            this.restored = !!(saved.firstName || saved.email);
        }
        const prog = this.readStore('session', PROGRESS_KEY);
        if (prog && prog.step >= 1 && prog.step <= 3) {
            // a refresh in the middle of a visit keeps the place and the chosen event
            this.step = prog.step;
            this.selectedEventId = prog.selectedEventId || undefined;
            this.cameFromForm = prog.cameFromForm !== false;
        }
    }

    // DM Sans is stored in the org (static resource) because the site does not allow fonts from other websites.
    // If it cannot be loaded the page simply keeps the system font.
    loadFont() {
        try {
            if (typeof FontFace === 'undefined' || !document.fonts) return;
            const face = new FontFace('DM Sans', 'url(' + DM_SANS + ') format("woff2")', { weight: '400 800', style: 'normal' });
            face.load().then((f) => document.fonts.add(f)).catch(() => {});
        } catch (e) {
            // keep the system font
        }
    }

    // Every detail the first two steps ask for is present and valid.
    isProfileComplete() {
        const f = this.form;
        const y = f.yearsOfExperience;
        return !!(f.firstName && f.firstName.trim() && f.lastName && f.lastName.trim()
            && f.email && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(f.email.trim())
            && f.jobTitle && f.qualification && f.company && f.company.trim()
            && y !== null && y !== undefined && !Number.isNaN(y) && y >= 0 && y <= 60);
    }

    get hasProfile() { return !!(this.form.firstName && this.form.email); }
    get whoName() { return ((this.form.firstName || '') + ' ' + (this.form.lastName || '')).trim(); }

    // "Edit details": back to the first step, keeping everything typed so far.
    handleEditDetails() {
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

    @wire(getOpenEvents)
    wiredEvents(value) {
        this.wiredEventsResult = value;
        if (value.data) {
            this.events = value.data;
            this.eventsLoaded = true;
            this.store('session', EVENTS_KEY, { at: Date.now(), events: value.data });
        } else if (value.error) {
            this.showError('Could not load events', value.error);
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
            dotStyle: 'background:' + { open: '#2E8B57', almost: '#E0A100', approval: '#D9373A', interest: '#1E6BE6' }[this.statusOf(e)]
        };
    }

    // "Change event": back to the event page. Nothing typed is lost.
    handleChangeEvent() {
        this.errors = {};
        this.errorText = '';
        this.selectedSeatIds = [];
        this.seatNotice = '';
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
    // Open event with a venue: the visitor picks exact seats on a map (step 4).
    get isSeatMapMode() { const e = this.selectedEvent; return !!e && e.state === 'OPEN' && !!e.hasVenue; }
    // Full event that takes special requests: the visitor says how many seats to ask for (step 4).
    get isQtyMode() { const e = this.selectedEvent; return !!e && e.state === 'REQUEST'; }
    // Interest-list event, or an older event without a venue: nothing to pick, just confirm.
    get isConfirmMode() { return !!this.selectedEvent && !this.isSeatMapMode && !this.isQtyMode; }
    get submitDisabled() {
        if (this.isSubmitting || !this.selectedEventId) return true;
        return this.isSeatMapMode && this.selectedSeatIds.length < 1;
    }
    get maxSeats() { return (this.seatMap && this.seatMap.maxPerTicket) || 5; }
    get pickedText() { return this.selectedSeatIds.length + ' of ' + this.maxSeats + ' selected'; }
    get pickedLabels() {
        const out = [];
        if (this.seatMap) {
            this.seatMap.sections.forEach((s) => s.rows.forEach((r) => r.seats.forEach((st) => {
                if (this.selectedSeatIds.includes(st.id)) out.push(st.label);
            })));
        }
        return out.join(', ');
    }
    get qtyOptions() {
        return [1, 2, 3, 4, 5].map((n) => ({ n, cls: 'qty' + (n === this.seatQty ? ' on' : '') }));
    }
    get seatStepTitle() { return this.isQtyMode ? 'How many seats?' : this.isConfirmMode ? 'Confirm' : 'Choose your seats'; }
    get seatStepSub() {
        const e = this.selectedEvent;
        const name = e ? e.name : '';
        if (this.isConfirmMode) {
            return this.selectedIsFull
                ? name + ' is full and takes no special requests. Join the interest list and we will tell you if a seat opens up.'
                : 'Check your details and book your seat for ' + name + '.';
        }
        return this.isQtyMode
            ? name + ' is full. Tell us how many seats you would like to ask for (up to 5).'
            : name + ' \u00B7 pick up to 5 seats. Grey seats are taken.';
    }
    get summaryTitle() {
        if (this.isSeatMapMode) return this.selectedSeatIds.length + ' of ' + this.maxSeats + ' selected';
        return this.isQtyMode ? 'Request seats' : 'Confirm';
    }
    get summarySub() {
        if (this.isSeatMapMode) return 'Up to ' + this.maxSeats + ' seats on one ticket';
        return this.isQtyMode ? 'A person will decide on your request' : this.selectedIsFull ? 'You will join the interest list' : 'One seat will be booked';
    }
    get pickedList() {
        if (this.isSeatMapMode) return this.pickedLabels ? this.pickedLabels.split(', ') : [];
        if (this.isQtyMode) return [this.seatQty + (this.seatQty === 1 ? ' seat requested' : ' seats requested')];
        return [this.selectedIsFull ? 'Interest list' : '1 seat'];
    }
    get seatSubmitLabel() {
        if (this.isConfirmMode) return this.selectedIsFull ? 'Join interest list' : 'Book my seat';
        if (this.isQtyMode) return 'Send request for ' + this.seatQty + (this.seatQty === 1 ? ' seat' : ' seats');
        const n = this.selectedSeatIds.length;
        return n ? 'Book ' + n + (n === 1 ? ' seat' : ' seats') : 'Choose a seat';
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
                    stateLabel: { open: 'Open', almost: 'Almost full', approval: 'Needs approval', interest: 'Full' }[s],
                    seatText,
                    dotStyle: 'background:' + dot,
                    photoStyle,
                    hasPhoto: !!e.imageUrl,
                    initial: (e.name || '?').trim().charAt(0).toUpperCase(),
                    cssClass: 'b2 ' + this.pastelOf(e.name) + (e.id === this.selectedEventId ? ' sel' : '')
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
        return {
            name: e.name,
            tagline: e.tagline || '',
            description: e.description || 'No description has been added for this event yet.',
            when: d
                ? d.toLocaleDateString([], { weekday: 'long', day: '2-digit', month: 'long', year: 'numeric' }) + ', ' +
                  d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
                : '',
            seats: e.state === 'OPEN'
                ? e.seatsLeft + (e.seatsLeft === 1 ? ' seat left' : ' seats left')
                : e.state === 'REQUEST' ? 'Full \u00B7 you can request a spot' : 'Full \u00B7 join the interest list',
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
    stopClick(event) { event.stopPropagation(); }

    // ---------- result screen ----------
    get resultKind() {
        const o = this.result.outcome;
        if (o === 'BOOKED') return 'booked';
        if (o === 'PENDING') return 'pending';
        if (o === 'FULL') return 'interest';
        return 'info';
    }
    get resultClass() { return 'result ' + this.resultKind; }
    get resultIcon() {
        return { booked: '✓', pending: '⏱', interest: '🔔', info: 'i' }[this.resultKind];
    }
    get resultTitle() {
        return {
            booked: "You're booked!",
            pending: 'Request sent',
            interest: "You're on the interest list",
            info: 'Already done'
        }[this.resultKind];
    }
    get resultSub() {
        return {
            booked: 'A confirmation email is on its way.',
            pending: "The event is full, so a person will decide. We'll email you.",
            interest: "We'll tell you if a seat opens up.",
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
            if (this.result.seatLabels) rows.push({ k: 'Seats', v: this.result.seatLabels });
        } else if (kind === 'pending') {
            if (this.result.seatCount) rows.push({ k: 'Seats asked', v: String(this.result.seatCount) });
            rows.push({ k: 'Status', v: 'Waiting for a decision' });
        } else if (kind === 'interest') {
            rows.push({ k: 'Status', v: 'Interested' });
        }
        return rows;
    }

    // ---------- ticket (result) ----------
    get ticketClass() {
        return 'ticket ' + { booked: 't-mint', pending: 't-but', interest: 't-lav', info: 't-pink' }[this.resultKind];
    }
    get ticketName() { return this.resultEvent ? this.resultEvent.name : ''; }
    get ticketRows() { return this.resultRows.filter((r) => !['Event', 'Reference', 'Seats'].includes(r.k)); }
    get ticketSeats() { return this.result.seatLabels ? this.result.seatLabels.split(', ') : []; }
    get ticketRef() { return this.result.registrationName || (this.resultKind === 'interest' ? 'On the list' : '\u2014'); }
    get ticketNote() {
        return {
            booked: 'Show this at the door. A confirmation email is on its way.',
            pending: 'We will email you as soon as a person has decided.',
            interest: 'We will email you if a seat opens up.',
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
        if (this.errors[name]) {
            this.errors = { ...this.errors, [name]: '' };
        }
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
        this.selectedSeatIds = [];
        if (this.isProfileComplete()) {
            this.cameFromForm = false;
            await this.handleToSeats();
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
        } else if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(f.email.trim())) {
            errors.email = 'Enter a valid email address.';
        }
        if (!f.jobTitle) errors.jobTitle = 'Select your job title.';
        if (!f.qualification) errors.qualification = 'Select your qualification.';
        if (!f.company || !f.company.trim()) errors.company = 'Enter your company.';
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
            const res = await registerCandidate({ input: { ...this.form, eventId: this.interestEventId } });
            await refreshApex(this.wiredEventsResult);
            this.interestResult = res;
            if ((res.outcome === 'FULL' && res.interestRecorded) || res.outcome === 'ALREADY') {
                this.modalState = 'done';
            } else {
                this.modalError = res.message || 'Something went wrong. Please try again.';
                this.modalState = 'form';
            }
        } catch (error) {
            this.modalError = this.errorMessage(error);
            this.modalState = 'form';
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
            } else if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(f.email.trim())) {
                errors.email = 'Enter a valid email address.';
            }
        } else if (this.step === 2) {
            if (!f.jobTitle) errors.jobTitle = 'Select your job title.';
            if (!f.qualification) errors.qualification = 'Select your qualification.';
            if (!f.company || !f.company.trim()) errors.company = 'Enter your company.';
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
                    await this.handleSubmit();   // interest list: no confirm screen
                } else {
                    await this.handleToSeats();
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
            this.selectedSeatIds = [];
            this.seatNotice = '';
            this.errorText = '';
            this.step = this.cameFromForm ? 2 : 3;
        } else if (this.step === 2) {
            this.step = 1;
        } else if (this.step === 1) {
            this.step = 3;
        }
        this.saveProgress();
    }

    // To the seat page: the seat map (open event with a venue), the how-many-seats picker (full event that takes
    // requests), or a plain confirm screen (interest list / older event).
    async handleToSeats() {
        if (!this.selectedEventId) return;
        this.errorText = '';
        this.seatNotice = '';
        this.selectedSeatIds = [];
        this.seatQty = 1;
        this.step = 4;
        this.saveProgress();
        if (this.isSeatMapMode) {
            await this.loadSeatMap();
        }
    }

    async loadSeatMap() {
        this.seatMapLoading = true;
        try {
            const raw = await getSeatMap({ eventId: this.selectedEventId });
            this.seatMap = this.buildMap(raw);
        } catch (error) {
            this.showError('Could not load the seats', error);
        } finally {
            this.seatMapLoading = false;
        }
    }

    // Group each section's seats into rows for display, marking the ones picked.
    buildMap(raw) {
        const picked = new Set(this.selectedSeatIds);
        return {
            maxPerTicket: raw.maxPerTicket || 5,
            venueName: raw.venueName,
            // One hall: all sections are merged into a single grid of rows A, B, C...
            sections: [(() => {
                const rows = [];
                const byRow = {};
                (raw.sections || []).forEach((sec) => (sec.seats || []).forEach((st) => {
                    if (!byRow[st.row]) {
                        byRow[st.row] = { row: st.row, seats: [] };
                        rows.push(byRow[st.row]);
                    }
                    byRow[st.row].seats.push({
                        id: st.id,
                        label: st.label,
                        num: st.num,
                        taken: st.taken,
                        cls: 'seat' + (st.taken ? ' taken' : '') + (picked.has(st.id) ? ' picked' : '')
                    });
                }));
                return { name: 'Hall', rows };
            })()]
        };
    }

    refreshSeatClasses() {
        if (this.seatMap) {
            this.seatMap = this.buildMap({
                maxPerTicket: this.seatMap.maxPerTicket,
                venueName: this.seatMap.venueName,
                sections: this.seatMap.sections.map((s) => ({
                    name: s.name,
                    seats: s.rows.reduce((acc, r) => acc.concat(r.seats.map((x) => ({ ...x, row: r.row }))), [])
                }))
            });
        }
    }

    handleSeatClick(event) {
        const id = event.currentTarget.dataset.id;
        const seat = this.findSeat(id);
        if (!seat || seat.taken) return;
        this.seatNotice = '';
        if (this.selectedSeatIds.includes(id)) {
            this.selectedSeatIds = this.selectedSeatIds.filter((s) => s !== id);
        } else if (this.selectedSeatIds.length >= this.maxSeats) {
            this.seatNotice = 'You can choose up to ' + this.maxSeats + ' seats on one ticket.';
            return;
        } else {
            this.selectedSeatIds = [...this.selectedSeatIds, id];
        }
        this.refreshSeatClasses();
    }

    findSeat(id) {
        let found = null;
        if (this.seatMap) {
            this.seatMap.sections.forEach((s) => s.rows.forEach((r) => r.seats.forEach((st) => {
                if (st.id === id) found = st;
            })));
        }
        return found;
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
            const input = { ...this.form, eventId: this.selectedEventId };
            if (this.step === 4 && this.isSeatMapMode) {
                input.seatIds = this.selectedSeatIds;
            } else if (this.step === 4 && this.isQtyMode) {
                input.seatCount = this.seatQty;
            }
            const res = await registerCandidate({ input });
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
                this.selectedSeatIds = [];
                this.saveProgress();
            }
        } catch (error) {
            this.showError('Registration failed', error);
            if (this.step === 4 && this.isSeatMapMode) {
                // someone may have taken a seat a moment ago: show the fresh map and let them choose again
                this.selectedSeatIds = [];
                await this.loadSeatMap();
            }
        } finally {
            this.isSubmitting = false;
        }
    }

    // "Register for another event": keep the person's details and go straight back to choosing an event.
    handleRegisterAnother() {
        this.selectedSeatIds = [];
        this.seatNotice = '';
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

// build 4
// build 6
// build 7
// build 8
