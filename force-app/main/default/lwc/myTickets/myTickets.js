import { LightningElement, api } from 'lwc';
import findByEmail from '@salesforce/apex/TicketLookup.findByEmail';

const EMAIL_PATTERN = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$/;
const WEEKDAYS = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
const MONTHS = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

function money(n) {
    const v = Number(n);
    return '₹' + v.toLocaleString('en-IN', { minimumFractionDigits: Number.isInteger(v) ? 0 : 2, maximumFractionDigits: 2 });
}

function dayTime(value) {
    return new Date(value).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
}

function fullDate(value) {
    const d = new Date(value);
    return d.toLocaleDateString([], { day: '2-digit', month: 'short', year: 'numeric' }) + ', ' + dayTime(value);
}

// "My tickets": the bookings made with an email, with their current status. The email starts as the one the
// visitor already gave on this device, and can be changed. FOR NOW nothing proves the email is theirs (see
// TicketLookup); add email verification before showing tickets once that exists.
// Tickets are split into Upcoming and Past. A ticket for an event that has already started shows a COMPLETED banner
// (CANCELLED when the event was cancelled).
// Events: back (go to the events page), failure { error } (a server error the page may want to handle, such as an
// expired security check).
export default class MyTickets extends LightningElement {
    @api email = '';
    @api visitPass;

    tickets = [];
    loading = false;
    loaded = false;
    message = '';
    typedEmail = '';
    emailError = '';
    shownFor = '';
    tab = 'upcoming';

    connectedCallback() {
        this.typedEmail = this.email || '';
        if (EMAIL_PATTERN.test(this.typedEmail.trim())) {
            this.load();
        }
    }

    handleEmail(event) {
        this.typedEmail = event.target.value;
        this.emailError = '';
    }

    handleKey(event) {
        if (event.key === 'Enter') this.load();
    }

    async load() {
        const email = (this.typedEmail || '').trim();
        if (!EMAIL_PATTERN.test(email)) {
            this.emailError = 'Enter the email you booked with.';
            return;
        }
        this.loading = true;
        this.message = '';
        try {
            this.tickets = (await findByEmail({ email, visitPass: this.visitPass })) || [];
            this.shownFor = email;
            // show the tab that has something in it
            if (this.tab === 'upcoming' && !this.allCards.some((c) => !c.isPast) && this.allCards.length) {
                this.tab = 'past';
            }
        } catch (error) {
            this.message = this.errorText(error);
            this.dispatchEvent(new CustomEvent('failure', { detail: { error } }));
        } finally {
            this.loading = false;
            this.loaded = true;
        }
    }

    errorText(error) {
        return (error && error.body && error.body.message) || (error && error.message) || 'We could not load your tickets. Please try again.';
    }

    handleBack() {
        this.dispatchEvent(new CustomEvent('back'));
    }

    handleRefresh() {
        this.load();
    }

    handleTab(event) {
        this.tab = event.currentTarget.dataset.tab;
    }

    // ---------- the cards ----------
    // every ticket, ready to show; upcoming ones soonest first, past ones most recent first
    get allCards() {
        const now = Date.now();
        const cards = this.tickets.map((t) => {
            const start = t.eventStart ? new Date(t.eventStart) : null;
            const cancelled = t.eventStatus === 'Cancelled';
            const isPast = !cancelled && !!start && start.getTime() < now;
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
                label = pay === 'Paid' ? 'Approved and paid' : 'Approved: payment needed';
                tone = pay === 'Paid' ? 'tint-mint' : 'tint-but';
            } else if (s === 'Rejected') {
                label = 'Not approved';
                tone = 'tint-pink';
            } else if (s === 'Interest List') {
                label = 'On the interest list';
                tone = 'tint-lav';
            }
            if (cancelled) tone = 'tint-pink';

            const chips = [];
            if (t.seats) chips.push({ k: 'seats', v: t.seats + (t.seats === 1 ? ' seat' : ' seats'), cssClass: 'chip' });
            if (t.attendeeName) chips.push({ k: 'name', v: t.attendeeName, cssClass: 'chip' });
            if (t.amount) {
                if (pay === 'Paid') chips.push({ k: 'pay', v: money(t.amount) + ' paid', cssClass: 'chip chip-ok' });
                else if (pay === 'Refunded') chips.push({ k: 'pay', v: money(t.amount) + ' refunded', cssClass: 'chip' });
                else chips.push({ k: 'pay', v: money(t.amount) + ' due', cssClass: 'chip chip-due' });
            }
            const meta = [];
            if (start) meta.push(dayTime(t.eventStart));
            if (t.venue) meta.push(t.venue);
            const banner = cancelled ? 'CANCELLED' : isPast ? 'COMPLETED' : '';
            return {
                ref: t.ref,
                name: t.eventName || 'Event',
                label,
                chips,
                isPast,
                sortKey: start ? start.getTime() : 0,
                hasDate: !!start,
                weekday: start ? WEEKDAYS[start.getDay()] : '',
                day: start ? String(start.getDate()) : '—',
                month: start ? MONTHS[start.getMonth()] : '',
                year: start ? String(start.getFullYear()) : '',
                meta: meta.join('  ·  '),
                bookedOn: t.bookedOn ? 'Booked on ' + fullDate(t.bookedOn) : '',
                banner,
                hasBanner: !!banner,
                bannerClass: cancelled ? 'banner cancelled' : 'banner',
                cssClass: 'ticket ' + tone + (isPast || cancelled ? ' past' : '')
            };
        });
        return cards;
    }

    get upcomingCards() {
        return this.allCards.filter((c) => !c.isPast && !c.banner).sort((a, b) => a.sortKey - b.sortKey);
    }
    get pastCards() {
        return this.allCards.filter((c) => c.isPast || c.banner).sort((a, b) => b.sortKey - a.sortKey);
    }
    get visibleCards() {
        if (this.tab === 'past') return this.pastCards;
        if (this.tab === 'all') return [...this.upcomingCards, ...this.pastCards];
        return this.upcomingCards;
    }

    // ---------- the summary and tabs ----------
    get hasTickets() { return this.tickets.length > 0; }
    get hasVisible() { return this.visibleCards.length > 0; }
    get showEmpty() { return this.loaded && !this.loading && !this.hasTickets && !this.message; }
    get emptyText() { return 'No bookings found for ' + this.shownFor + '. Check the email, or book an event.'; }
    get emptyTabText() {
        return this.tab === 'past' ? 'No past events yet.' : 'No upcoming events. Browse events to book one.';
    }
    get stats() {
        const live = this.allCards.filter((c) => !c.banner || c.isPast);
        const seats = this.tickets.reduce((n, t) => n + (t.seats || 0), 0);
        const paid = this.tickets.reduce((n, t) => n + (t.paymentStatus === 'Paid' && t.amount ? Number(t.amount) : 0), 0);
        return [
            { k: 'up', n: String(this.upcomingCards.length), label: 'Upcoming' },
            { k: 'past', n: String(live.filter((c) => c.isPast).length), label: 'Completed' },
            { k: 'seats', n: String(seats), label: 'Seats booked' },
            { k: 'paid', n: paid ? money(paid) : '₹0', label: 'Total paid' }
        ];
    }
    get tabs() {
        const defs = [
            { id: 'upcoming', label: 'Upcoming', n: this.upcomingCards.length },
            { id: 'past', label: 'Past', n: this.pastCards.length },
            { id: 'all', label: 'All', n: this.tickets.length }
        ];
        return defs.map((d) => ({ ...d, cssClass: 'tab' + (this.tab === d.id ? ' on' : ''), selected: this.tab === d.id ? 'true' : 'false' }));
    }
}
