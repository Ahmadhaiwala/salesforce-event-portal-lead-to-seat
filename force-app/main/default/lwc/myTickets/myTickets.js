import { LightningElement, api } from 'lwc';
import findByEmail from '@salesforce/apex/TicketLookup.findByEmail';

const EMAIL_PATTERN = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$/;

function money(n) {
    const v = Number(n);
    return '₹' + v.toLocaleString('en-IN', { minimumFractionDigits: Number.isInteger(v) ? 0 : 2, maximumFractionDigits: 2 });
}

function when(value) {
    if (!value) return '';
    const d = new Date(value);
    return d.toLocaleDateString([], { day: '2-digit', month: 'short', year: 'numeric' }) + ', ' +
        d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
}

// "My tickets": the bookings made with an email, with their current status. The email starts as the one the
// visitor already gave on this device, and can be changed. FOR NOW nothing proves the email is theirs (see
// TicketLookup); add email verification before showing tickets once that exists.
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

    // ---------- what the page shows ----------
    get hasTickets() { return this.tickets.length > 0; }
    get showEmpty() { return this.loaded && !this.loading && !this.hasTickets && !this.message; }
    get emptyText() { return 'No bookings found for ' + this.shownFor + '. Check the email, or book an event.'; }
    get countText() {
        const n = this.tickets.length;
        return n + (n === 1 ? ' ticket' : ' tickets');
    }

    get cards() {
        return this.tickets.map((t) => {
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
            let payment = '';
            if (t.amount) {
                if (pay === 'Paid') payment = 'Paid ' + money(t.amount) + (t.paidOn ? ' on ' + when(t.paidOn) : '');
                else if (pay === 'Refunded') payment = money(t.amount) + ' refunded';
                else payment = money(t.amount) + ' due';
            }
            const rows = [];
            if (t.eventStart) rows.push({ k: 'When', v: when(t.eventStart) });
            if (t.venue) rows.push({ k: 'Where', v: t.venue });
            if (t.seats) rows.push({ k: 'Seats', v: String(t.seats) });
            if (t.attendeeName) rows.push({ k: 'Name', v: t.attendeeName });
            if (payment) rows.push({ k: 'Payment', v: payment });
            if (t.bookedOn) rows.push({ k: 'Booked on', v: when(t.bookedOn) });
            return { ref: t.ref, name: t.eventName || 'Event', label, rows, cssClass: 'card ' + tone };
        });
    }
}
