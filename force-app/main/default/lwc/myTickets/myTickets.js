import { LightningElement, api } from 'lwc';
import findByEmail from '@salesforce/apex/TicketLookup.findByEmail';
import startTicketPayment from '@salesforce/apex/TicketLookup.startPayment';
import completePayment from '@salesforce/apex/PaymentController.completePayment';
import createSupportCase from '@salesforce/apex/SupportCaseService.createCase';
import { qrPath } from 'c/qrCode';

const HELP_TOPICS = ['Payment', 'Booking change', 'Seat', 'Login', 'Website problem', 'Event question', 'Other'];
const EMAIL_PATTERN = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$/;
const WEEKDAYS = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
const WEEKDAYS_LONG = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const MONTHS = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
const MONTHS_LONG = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const DAY_MS = 86400000;

function money(n) {
    const v = Number(n);
    return '₹' + v.toLocaleString('en-IN', { minimumFractionDigits: Number.isInteger(v) ? 0 : 2, maximumFractionDigits: 2 });
}

function timeOf(value) {
    return new Date(value).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
}

// "8 Dec 2026, 1:13 PM"
function stamp(value) {
    const d = new Date(value);
    return d.getDate() + ' ' + MONTHS_LONG[d.getMonth()] + ' ' + d.getFullYear() + ', ' + timeOf(value);
}

// "8 Dec, 1:13 PM"
function stampShort(value) {
    const d = new Date(value);
    return d.getDate() + ' ' + MONTHS_LONG[d.getMonth()] + ', ' + timeOf(value);
}

function startOfDay(d) {
    const x = new Date(d);
    x.setHours(0, 0, 0, 0);
    return x;
}

// whole calendar days from today to the date (negative = in the past)
function dayDiff(date, now) {
    return Math.round((startOfDay(date) - startOfDay(now)) / DAY_MS);
}

// "Today", "Tomorrow", "In 3 days", "In 2 weeks", "Yesterday", "5 days ago", "3 weeks ago", "2 months ago"
function countdown(date, now) {
    const d = dayDiff(date, now);
    if (d === 0) return 'Today';
    if (d === 1) return 'Tomorrow';
    if (d === -1) return 'Yesterday';
    if (d > 1) {
        if (d < 14) return 'In ' + d + ' days';
        if (d < 60) return 'In ' + Math.round(d / 7) + ' weeks';
        return 'In ' + Math.round(d / 30) + ' months';
    }
    const a = -d;
    if (a < 14) return a + ' days ago';
    if (a < 60) return Math.round(a / 7) + ' weeks ago';
    return Math.round(a / 30) + ' months ago';
}

// 20261209T043000Z, the format Google Calendar takes
function calStamp(date) {
    return new Date(date).toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '');
}

// "My tickets": the bookings made with an email, with their current status, as a timeline by month. Tapping a
// ticket opens it on its own, full page, for showing at the door. FOR NOW nothing proves the email is theirs (see
// TicketLookup); add email verification before showing tickets once that exists.
// A ticket for an event that has already started shows a COMPLETED stamp (CANCELLED when the event was cancelled).
// Events: back (go to the events page), failure { error } (a server error the page may want to handle, such as an
// expired security check).
export default class MyTickets extends LightningElement {
    @api email = '';
    @api firstName = '';
    @api visitPass;

    tickets = [];
    loading = false;
    loaded = false;
    message = '';
    typedEmail = '';
    emailError = '';
    shownFor = '';
    editingEmail = false;
    tab = 'upcoming';
    openRef = '';
    // paying for an approved request from here
    paying = false;
    payOrderId = '';
    payMessage = '';
    payOk = '';
    // "Get help" on a ticket
    helpOpen = false;
    helpTopic = '';
    helpText = '';
    helpBusy = false;
    helpError = '';
    helpDone = '';

    connectedCallback() {
        this.typedEmail = this.email || '';
        if (EMAIL_PATTERN.test(this.typedEmail.trim())) {
            this.load();
        } else {
            this.editingEmail = true;
        }
        this.onKey = (event) => {
            if (event.key === 'Escape' && this.openRef) this.handleCloseTicket();
        };
        window.addEventListener('keydown', this.onKey);
    }

    disconnectedCallback() {
        window.removeEventListener('keydown', this.onKey);
    }

    // ---------- loading ----------
    handleEmail(event) {
        this.typedEmail = event.target.value;
        this.emailError = '';
    }

    handleEmailKey(event) {
        if (event.key === 'Enter') this.load();
    }

    handleChangeEmail() {
        this.editingEmail = true;
    }

    async load() {
        const email = (this.typedEmail || '').trim();
        if (!EMAIL_PATTERN.test(email)) {
            this.emailError = 'Enter the email you booked with.';
            return;
        }
        this.loading = true;
        this.message = '';
        this.openRef = '';
        try {
            this.tickets = (await findByEmail({ email, visitPass: this.visitPass })) || [];
            this.shownFor = email;
            this.editingEmail = false;
            this.dispatchEvent(new CustomEvent('count', { detail: { upcoming: this.upcomingCards.length, email } }));
            // show the tab that has something in it
            if (this.tab === 'upcoming' && !this.upcomingCards.length && this.pastCards.length) {
                this.tab = 'past';
            }
        } catch (error) {
            this.message = (error && error.body && error.body.message) || (error && error.message)
                || 'We could not load your tickets. Please try again.';
            this.dispatchEvent(new CustomEvent('failure', { detail: { error } }));
        } finally {
            this.loading = false;
            this.loaded = true;
        }
    }

    handleBack() {
        this.dispatchEvent(new CustomEvent('back'));
    }

    handleTab(event) {
        this.tab = event.currentTarget.dataset.tab;
    }

    // ---------- opening one ticket ----------
    handleOpenTicket(event) {
        this.resetHelp();
        this.openRef = event.currentTarget.dataset.ref;
        this.payMessage = '';
        this.payOk = '';
        this.scrollToTop();
    }

    handleTicketKey(event) {
        if (event.key === 'Enter' || event.key === ' ') {
            event.preventDefault();
            this.handleOpenTicket(event);
        }
    }

    handleCloseTicket() {
        this.resetHelp();
        this.openRef = '';
        this.scrollToTop();
    }

    scrollToTop() {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => {
            this.template.host.scrollTop = 0;
        });
    }

    // ---------- asking for help about this ticket ----------
    // Makes a support Case on the server, linked to this booking (the server checks the email owns it).
    resetHelp() {
        this.helpOpen = false;
        this.helpTopic = '';
        this.helpText = '';
        this.helpBusy = false;
        this.helpError = '';
        this.helpDone = '';
    }

    handleToggleHelp() {
        if (this.helpOpen) {
            this.resetHelp();
        } else {
            this.helpOpen = true;
            this.helpDone = '';
            this.helpError = '';
        }
    }

    handleHelpTopic(event) { this.helpTopic = event.target.value; this.helpError = ''; }
    handleHelpText(event) { this.helpText = event.target.value; this.helpError = ''; }

    async handleHelpSend() {
        const t = this.openTicket;
        if (!t || this.helpBusy) return;
        if (!this.helpTopic) { this.helpError = 'Choose what your request is about.'; return; }
        if ((this.helpText || '').trim().length < 5) { this.helpError = 'Tell us a little more about the problem.'; return; }
        this.helpBusy = true;
        this.helpError = '';
        try {
            const res = await createSupportCase({
                input: { email: this.shownFor || this.typedEmail, topic: this.helpTopic, message: this.helpText, ref: t.ref },
                visitPass: this.visitPass
            });
            this.helpDone = 'Request sent. Your case number is ' + res.caseNumber + '. We will reply by email to ' + (this.shownFor || this.typedEmail) + '.';
            this.helpText = '';
        } catch (error) {
            this.helpError = (error && error.body && error.body.message) || (error && error.message)
                || 'We could not send your request. Please try again.';
        } finally {
            this.helpBusy = false;
        }
    }

    get helpExpanded() { return this.helpOpen ? 'true' : 'false'; }
    get hasHelpDone() { return !!this.helpDone; }
    get hasHelpError() { return !!this.helpError; }
    get helpSendLabel() { return this.helpBusy ? 'Sending...' : 'Send request'; }
    get topicOptions() {
        return [{ value: '', label: 'Choose a topic', selected: !this.helpTopic }].concat(
            HELP_TOPICS.map((v) => ({ value: v, label: v, selected: v === this.helpTopic }))
        );
    }

    // ---------- paying for an approved request ----------
    // The server makes an order for this booking; the Razorpay window opens on this page. When it says "paid" the
    // server asks Razorpay itself before the booking is marked paid, then the tickets are loaded again.
    async handlePay() {
        const t = this.openTicket;
        if (!t || this.paying) return;
        this.paying = true;
        this.payMessage = '';
        this.payOk = '';
        try {
            const start = await startTicketPayment({ email: this.shownFor || this.typedEmail, ref: t.ref, visitPass: this.visitPass });
            const checkout = this.template.querySelector('c-razorpay-checkout');
            if (!start || !start.orderId || !start.keyId || !checkout) {
                throw new Error('We could not start the payment. Please try again.');
            }
            this.payOrderId = start.orderId;
            checkout.open({
                key: start.keyId,
                orderId: start.orderId,
                amountPaise: start.amountPaise,
                description: start.description,
                name: start.payerName,
                email: start.payerEmail
            });
        } catch (error) {
            this.payMessage = (error && error.body && error.body.message) || (error && error.message)
                || 'We could not start the payment. Please try again.';
            this.dispatchEvent(new CustomEvent('failure', { detail: { error } }));
        } finally {
            this.paying = false;
        }
    }

    async handlePaid() {
        this.paying = true;
        this.payOk = 'Payment received. Confirming your ticket...';
        const keep = this.openRef;
        try {
            const res = await completePayment({ linkId: this.payOrderId });
            if (res && res.outcome === 'BOOKED') {
                this.payOk = 'Paid. Your ticket is ready.';
            } else if (res && res.outcome === 'REFUND') {
                this.payOk = '';
                this.payMessage = res.message;
            } else {
                this.payOk = 'We have not heard back from the bank yet. This can take a minute: this page will show Paid once it arrives.';
            }
            await this.load();
            this.openRef = keep;
        } catch (error) {
            this.payOk = '';
            this.payMessage = (error && error.body && error.body.message) || (error && error.message)
                || 'We could not confirm your payment just now. If money was taken, it will show here shortly.';
        } finally {
            this.paying = false;
        }
    }

    handlePayClosed(event) {
        const reason = event && event.detail ? event.detail.reason : '';
        this.paying = false;
        this.payMessage = reason || 'Payment cancelled. Nothing was charged. You can try again whenever you are ready.';
    }

    get payDisabled() { return this.paying; }
    get payLabel() {
        const t = this.openTicket;
        return this.paying ? 'One moment...' : 'Pay ' + (t && t.amount ? money(t.amount) : '') + ' now';
    }
    get hasPayMessage() { return !!this.payMessage; }
    get hasPayOk() { return !!this.payOk; }

    handleAddToCalendar() {
        const t = this.openTicket;
        if (!t || !t.eventStart) return;
        const start = new Date(t.eventStart);
        const end = new Date(start.getTime() + 60 * 60 * 1000);
        const url = 'https://calendar.google.com/calendar/render?action=TEMPLATE'
            + '&text=' + encodeURIComponent(t.eventName || 'Event')
            + '&dates=' + calStamp(start) + '/' + calStamp(end)
            + '&details=' + encodeURIComponent('Registration ' + t.ref)
            + (t.venue ? '&location=' + encodeURIComponent(t.venue) : '');
        window.open(url, '_blank', 'noopener');
    }

    // ---------- every ticket, ready to show ----------
    get allCards() {
        const now = new Date();
        return this.tickets.map((t) => this.toCard(t, now));
    }

    toCard(t, now) {
        const start = t.eventStart ? new Date(t.eventStart) : null;
        const cancelled = t.eventStatus === 'Cancelled';
        const isPast = !cancelled && !!start && start.getTime() < now.getTime();
        const s = t.status;
        const pay = t.paymentStatus;
        let label = s;
        let tone = 'tint-but';
        if (pay === 'Refunded') {
            label = 'Refunded';
            tone = 'tint-pink';
        } else if (s === 'Confirmed') {
            label = 'Booked';
            tone = 'tint-mint';
        } else if (s === 'Pending Approval') {
            label = 'Waiting for approval';
        } else if (s === 'Approved') {
            label = pay === 'Paid' ? 'Approved and paid' : 'Payment needed';
            tone = pay === 'Paid' ? 'tint-mint' : 'tint-but';
        } else if (s === 'Rejected') {
            label = 'Not approved';
            tone = 'tint-pink';
        } else if (s === 'Interest List') {
            label = 'On the interest list';
            tone = 'tint-lav';
        }
        if (cancelled) tone = 'tint-pink';
        const banner = cancelled ? 'CANCELLED' : isPast ? 'COMPLETED' : '';

        const chips = [];
        if (t.seats) chips.push({ k: 'seats', v: t.seats + (t.seats === 1 ? ' seat' : ' seats'), cssClass: 'chip' });
        if (t.amount) {
            if (pay === 'Paid') chips.push({ k: 'pay', v: money(t.amount) + ' paid', cssClass: 'chip chip-ok' });
            else if (pay === 'Refunded') chips.push({ k: 'pay', v: money(t.amount) + ' refunded', cssClass: 'chip' });
            else chips.push({ k: 'pay', v: money(t.amount) + ' due', cssClass: 'chip chip-due' });
        }
        return {
            ref: t.ref,
            name: t.eventName || 'Event',
            label,
            chips,
            isPast,
            banner,
            hasBanner: !!banner,
            bannerClass: cancelled ? 'stamp cancelled' : 'stamp',
            payable: !!t.payable,
            stubLabel: t.payable ? 'PAY NOW' : 'OPEN TICKET',
            stubClass: 'stub' + (t.payable ? ' stub-pay' : ''),
            sortKey: start ? start.getTime() : 0,
            dayKey: start ? start.getFullYear() + '-' + start.getMonth() + '-' + start.getDate() : 'none',
            monthKey: start ? start.getFullYear() + '-' + start.getMonth() : 'none',
            monthLabel: start ? MONTHS[start.getMonth()] + ' ' + start.getFullYear() : 'NO DATE',
            weekday: start ? WEEKDAYS[start.getDay()] : '',
            day: start ? String(start.getDate()) : '—',
            time: start ? timeOf(t.eventStart) : '',
            countdown: start && !cancelled ? countdown(start, now) : '',
            hasCountdown: !!start && !cancelled,
            cssClass: 'tk ' + tone + (isPast || cancelled ? ' past' : '')
        };
    }

    get upcomingCards() {
        return this.allCards.filter((c) => !c.isPast && !c.banner).sort((a, b) => a.sortKey - b.sortKey);
    }
    get pastCards() {
        return this.allCards.filter((c) => c.isPast || c.banner).sort((a, b) => b.sortKey - a.sortKey);
    }

    // ---------- the timeline: months, then days, then tickets ----------
    get sections() {
        const up = this.tab === 'past' ? [] : this.upcomingCards;
        const past = this.tab === 'upcoming' ? [] : this.pastCards;
        const nextRef = this.upcomingCards.length ? this.upcomingCards[0].ref : '';
        const out = [];
        [[up, false], [past, true]].forEach(([cards, isPast]) => {
            let sec = null;
            let day = null;
            cards.forEach((c) => {
                if (!sec || sec.monthKey !== c.monthKey) {
                    sec = {
                        key: (isPast ? 'p-' : 'u-') + c.monthKey,
                        monthKey: c.monthKey,
                        label: c.monthLabel,
                        pillClass: 'mon' + (isPast ? ' mon-past' : ''),
                        days: []
                    };
                    out.push(sec);
                    day = null;
                }
                if (!day || day.dayKey !== c.dayKey) {
                    day = {
                        key: sec.key + '-' + c.dayKey,
                        dayKey: c.dayKey,
                        weekday: c.weekday,
                        day: c.day,
                        railClass: 'rail' + (isPast ? ' rail-past' : ''),
                        dotClass: 'dot' + (isPast ? ' dot-past' : ''),
                        tickets: []
                    };
                    sec.days.push(day);
                }
                day.tickets.push({
                    ...c,
                    isNext: !isPast && c.ref === nextRef,
                    countdownClass: !isPast && c.ref === nextRef ? 'chip chip-next' : 'chip'
                });
            });
        });
        // the last day of the list ends the rail
        out.forEach((sec, si) => sec.days.forEach((d, di) => {
            d.rowClass = 'row' + (si === out.length - 1 && di === sec.days.length - 1 ? ' last' : '');
        }));
        return out;
    }

    // ---------- the page around the list ----------
    get hasTickets() { return this.tickets.length > 0; }
    get showList() { return this.hasTickets && !this.openRef; }
    get hasSections() { return this.sections.length > 0; }
    get showEmpty() { return this.loaded && !this.loading && !this.hasTickets && !this.message; }
    get emptyText() { return 'No bookings found for ' + this.shownFor + '. Check the email, or book an event.'; }
    get emptyTabText() { return this.tab === 'past' ? 'No past events yet.' : 'No upcoming events. Browse events to book one.'; }
    get showEmailLine() { return !this.editingEmail && !!this.shownFor; }

    get hello() { return this.firstName ? 'Hi ' + this.firstName : 'Hi there'; }
    get summary() {
        const up = this.upcomingCards;
        if (!up.length) return 'No upcoming events.';
        const n = up.length;
        const when = up[0].countdown;
        return n + ' upcoming ' + (n === 1 ? 'event' : 'events') + '. Next one is ' + (when ? when.charAt(0).toLowerCase() + when.slice(1) : 'soon') + '.';
    }

    get tabs() {
        const defs = [
            { id: 'upcoming', label: 'Upcoming', n: this.upcomingCards.length },
            { id: 'past', label: 'Past', n: this.pastCards.length },
            { id: 'all', label: 'All', n: this.tickets.length }
        ];
        return defs.map((d) => ({ ...d, cssClass: 'tab' + (this.tab === d.id ? ' on' : ''), selected: this.tab === d.id ? 'true' : 'false' }));
    }

    // ---------- one ticket, full page ----------
    get openTicket() {
        return this.tickets.find((t) => t.ref === this.openRef) || null;
    }
    get showDetail() { return !!this.openTicket; }

    get detail() {
        const t = this.openTicket;
        if (!t) return null;
        const now = new Date();
        const card = this.toCard(t, now);
        const start = t.eventStart ? new Date(t.eventStart) : null;
        const pay = t.paymentStatus;
        const validAtDoor = (t.status === 'Confirmed' || (t.status === 'Approved' && pay === 'Paid')) && pay !== 'Refunded' && t.eventStatus !== 'Cancelled';

        const facts = [];
        if (t.attendeeName) facts.push({ k: 'who', label: 'ATTENDEE', v: t.attendeeName, cssClass: '' });
        if (t.seats) facts.push({ k: 'seats', label: 'SEATS', v: t.seats + (t.seats === 1 ? ' seat' : ' seats'), cssClass: '' });
        if (Array.isArray(t.guests) && t.guests.length) facts.push({ k: 'guests', label: 'OTHER ATTENDEES', v: t.guests.join(', '), cssClass: '' });
        if (t.venue) facts.push({ k: 'where', label: 'WHERE', v: t.venue, cssClass: '' });
        if (t.amount) {
            facts.push({
                k: 'amount',
                label: pay === 'Paid' ? 'PAID' : pay === 'Refunded' ? 'REFUNDED' : 'DUE',
                v: money(t.amount),
                cssClass: pay === 'Paid' ? 'ok' : ''
            });
        }

        // the steps from booking to the event
        const steps = [];
        const s = t.status;
        if (s === 'Interest List') {
            steps.push({ k: 1, label: 'On the list', when: stampShort(t.bookedOn), done: true });
        } else if (s === 'Rejected') {
            steps.push({ k: 1, label: 'Requested', when: stampShort(t.bookedOn), done: true });
            steps.push({ k: 2, label: 'Not approved', when: '', done: true, bad: true });
        } else {
            const needsApproval = s === 'Pending Approval' || s === 'Approved';
            steps.push({ k: 1, label: needsApproval ? 'Requested' : 'Booked', when: stampShort(t.bookedOn), done: true });
            if (needsApproval) {
                steps.push({ k: 2, label: 'Approved', when: s === 'Approved' ? 'Done' : 'Waiting', done: s === 'Approved' });
            }
            if (t.amount) {
                steps.push({
                    k: 3,
                    label: pay === 'Refunded' ? 'Refunded' : 'Paid',
                    when: pay === 'Paid' && t.paidOn ? stampShort(t.paidOn) : pay === 'Refunded' ? 'Done' : 'Not yet',
                    done: pay === 'Paid' || pay === 'Refunded'
                });
            }
            steps.push({
                k: 4,
                label: 'Event day',
                when: start ? stampShort(t.eventStart) : '',
                done: card.isPast
            });
        }
        steps.forEach((st, i) => {
            st.mark = st.bad ? '✕' : st.done ? '✓' : String(i + 1);
            st.cssClass = 'st' + (st.done ? ' on' : ' off') + (st.bad ? ' bad' : '');
        });

        // the payment card
        let payRows = [];
        let payNote = '';
        if (t.amount) {
            const unit = t.seats ? Number(t.amount) / t.seats : 0;
            if (t.seats > 1 && Number.isFinite(unit)) {
                payRows.push({ k: 'unit', label: t.seats + ' seats × ' + money(unit), v: money(t.amount), strong: false });
            }
            payRows.push({
                k: 'total',
                label: pay === 'Paid' ? 'Paid' : pay === 'Refunded' ? 'Refunded' : 'Amount due',
                v: money(t.amount),
                strong: true,
                cssClass: 'prow strong' + (pay === 'Paid' ? ' ok' : '')
            });
            payNote = pay === 'Paid' && t.paidOn ? 'Paid on ' + stamp(t.paidOn) : '';
        }
        payRows = payRows.map((r) => ({ ...r, cssClass: r.cssClass || 'prow' }));

        return {
            ref: t.ref,
            name: card.name,
            label: card.label,
            cssClass: 'big ' + card.cssClass.replace('tk ', ''),
            countdown: card.countdown,
            hasCountdown: card.hasCountdown,
            when: start
                ? WEEKDAYS_LONG[start.getDay()] + ' ' + start.getDate() + ' ' + MONTHS_LONG[start.getMonth()] + ' ' + start.getFullYear() + '  ·  ' + timeOf(t.eventStart)
                : '',
            facts,
            steps,
            stepsStyle: '--n:' + steps.length,
            payRows,
            hasPay: payRows.length > 0,
            payNote,
            hasPayNote: !!payNote,
            banner: card.banner,
            hasBanner: card.hasBanner,
            bannerClass: card.bannerClass,
            validAtDoor,
            payable: !!t.payable,
            payAmount: t.amount ? money(t.amount) : '',
            notValidText: t.eventStatus === 'Cancelled'
                ? 'This event was cancelled.'
                : s === 'Pending Approval'
                    ? 'Not valid yet. A person is deciding on your request.'
                    : s === 'Rejected'
                        ? 'This request was not approved.'
                        : s === 'Interest List'
                            ? 'You are on the interest list. This is not a ticket.'
                            : pay === 'Refunded'
                                ? 'This booking was refunded.'
                                : 'Not valid yet. Payment is needed.',
            canAddToCalendar: !!start && !card.isPast && t.eventStatus !== 'Cancelled',
            bookedOn: t.bookedOn ? 'Booked on ' + stamp(t.bookedOn) : ''
        };
    }

    // the scan code holds just the reference (a door scanner looks the booking up from it)
    get qr() {
        const t = this.openTicket;
        if (!t) return { viewBox: '0 0 1 1', d: '' };
        const { size, path } = qrPath(t.ref);
        return { viewBox: '-2 -2 ' + (size + 4) + ' ' + (size + 4), d: path };
    }
    get qrViewBox() { return this.qr.viewBox; }
    get qrD() { return this.qr.d; }
}
