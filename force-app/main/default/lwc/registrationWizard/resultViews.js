// What the last screen says after booking: the title, the rows and the ticket.
import { formatPrice } from './eventViews';

// ---------- result screen ----------
export function resultKind(wizard) {
    const o = wizard.result.outcome;
    if (o === 'BOOKED') return 'booked';
    if (o === 'PENDING') return 'pending';
    if (o === 'FULL') return 'interest';
    if (o === 'PENDING_PAYMENT') return 'waiting';
    if (o === 'NOT_PAID' || o === 'REFUND' || o === 'SOLD_OUT') return 'failed';
    return 'info';
}

export function resultIcon(wizard) {
    return { booked: '✓', pending: '⏱', waiting: '⏱', failed: '!', interest: '🔔', info: 'i' }[wizard.resultKind];
}

export function resultTitle(wizard) {
    return {
        booked: "You're booked!",
        pending: 'Request sent',
        interest: "You're on the interest list",
        waiting: 'Waiting for your payment',
        failed: 'Not booked',
        info: 'Already done'
    }[wizard.resultKind];
}

export function resultSub(wizard) {
    return {
        booked: wizard.hasMoreSeats
            ? 'Your extra seats are booked. You now hold ' + wizard.result.totalSeats + ' seats for this event.'
            : 'A confirmation email is on its way.',
        pending: "The event is full, so a person will decide. We'll email you.",
        interest: "We'll tell you if a seat opens up.",
        waiting: wizard.result.message,
        failed: wizard.result.message,
        info: wizard.result.message
    }[wizard.resultKind];
}

export function resultRows(wizard) {
    const rows = [];
    const ev = wizard.resultEvent;
    if (ev) {
        rows.push({ k: 'Event', v: ev.name });
        if (ev.startDate) {
            const d = new Date(ev.startDate);
            rows.push({
                k: 'When',
                v:
                    d.toLocaleDateString([], { day: '2-digit', month: 'short', year: 'numeric' }) +
                    ', ' +
                    d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
            });
        }
    }
    const kind = wizard.resultKind;
    if (kind === 'booked' && wizard.result.registrationName) {
        rows.push({ k: 'Reference', v: wizard.result.registrationName });
        if (wizard.result.seatCount)
            rows.push({ k: wizard.hasMoreSeats ? 'Seats added' : 'Seats', v: String(wizard.result.seatCount) });
        if (wizard.hasMoreSeats) rows.push({ k: 'All your seats', v: String(wizard.result.totalSeats) });
        if (wizard.hasGuestNames) rows.push({ k: 'Other attendees', v: wizard.result.guestNames.join(', ') });
        if (wizard.result.totalPrice) rows.push({ k: 'Total', v: formatPrice(wizard.result.totalPrice) });
    } else if (kind === 'pending') {
        if (wizard.result.seatCount) rows.push({ k: 'Seats asked', v: String(wizard.result.seatCount) });
        if (wizard.hasGuestNames) rows.push({ k: 'Other attendees', v: wizard.result.guestNames.join(', ') });
        if (wizard.result.totalPrice) rows.push({ k: 'Total if approved', v: formatPrice(wizard.result.totalPrice) });
        rows.push({ k: 'Status', v: 'Waiting for a decision' });
    } else if (kind === 'interest') {
        rows.push({ k: 'Status', v: 'Interested' });
    }
    return rows;
}

// ---------- ticket (result) ----------
export function ticketClass(wizard) {
    return (
        'ticket ' +
        {
            booked: 't-mint',
            pending: 't-but',
            waiting: 't-but',
            failed: 't-pink',
            interest: 't-lav',
            info: 't-pink'
        }[wizard.resultKind]
    );
}

export function ticketRows(wizard) {
    return wizard.resultRows.filter((r) => !['Event', 'Reference'].includes(r.k));
}

export function ticketRef(wizard) {
    return wizard.result.registrationName || (wizard.resultKind === 'interest' ? 'On the list' : '\u2014');
}

export function ticketNote(wizard) {
    return {
        booked: 'Show this at the door. A confirmation email is on its way.',
        pending: 'We will email you as soon as a person has decided.',
        interest: 'We will email you if a seat opens up.',
        waiting: 'Payments can take a minute to show up. If you have paid, press Check again.',
        failed: '',
        info: ''
    }[wizard.resultKind];
}
