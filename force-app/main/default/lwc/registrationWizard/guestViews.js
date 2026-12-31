// The other people on a group booking: what is missing in each form, and the dots and chairs that show progress.
import { EMAIL_PATTERN } from './formRules';

export const TABLE_CENTER = 85; // the round table on the seat step: its middle and how far the chairs sit from it, in px
export const TABLE_RADIUS = 64;

// What is wrong with one attendee ('' when fine). The email must also differ from the booker's and from the
// attendees before it.
export function guestProblems(wizard, g, i) {
    const p = { firstName: '', lastName: '', email: '' };
    if (!(g.firstName || '').trim()) p.firstName = 'Enter first name.';
    if (!(g.lastName || '').trim()) p.lastName = 'Enter last name.';
    const e = (g.email || '').trim().toLowerCase();
    if (!e) {
        p.email = 'Enter an email.';
    } else if (!EMAIL_PATTERN.test(e)) {
        p.email = 'Enter a valid email address.';
    } else if (e === wizard.whoEmail.toLowerCase()) {
        p.email = "That is your own email. Use the attendee's own.";
    } else if (wizard.guests.slice(0, i).some((o) => (o.email || '').trim().toLowerCase() === e)) {
        p.email = 'Already used for another attendee.';
    }
    return p;
}

export function guestHasProblems(wizard, g, i) {
    const p = guestProblems(wizard, g, i);
    return !!(p.firstName || p.lastName || p.email);
}

// The attendee on the open page, with the messages to show under each field. A field's message shows once the
// person has left it, or after pressing the button with it wrong.
export function currentGuest(wizard) {
    const i = wizard.openGuest;
    const g = wizard.guests[i];
    if (!g || i < 0 || i >= wizard.guestsNeeded) return null;
    const p = guestProblems(wizard, g, i);
    const t = g.touched || {};
    const show = (f) => (wizard.guestsShowAll || t[f] ? p[f] : '');
    const cls = (f) => (show(f) ? 'input input-bad' : 'input');
    const title = 'Attendee ' + wizard.guestNumber(i);
    return {
        i,
        title,
        firstName: g.firstName,
        lastName: g.lastName,
        email: g.email,
        phone: g.phone,
        firstErr: show('firstName'),
        lastErr: show('lastName'),
        emailErr: show('email'),
        firstCls: cls('firstName'),
        lastCls: cls('lastName'),
        emailCls: cls('email'),
        firstLabel: title + ' first name',
        lastLabel: title + ' last name',
        emailLabel: title + ' email',
        phoneLabel: title + ' phone, optional'
    };
}

// one dot for each person on the booking: ticked when done, dark for the open page, grey when still to add
export function guestDots(wizard) {
    const out = [];
    if (!wizard.addSeatsInfo) {
        out.push({
            key: 'you',
            i: -1,
            isYou: true,
            done: true,
            cur: false,
            num: 1,
            cls: 's3d ok',
            label: 'You, done'
        });
    }
    for (let i = 0; i < wizard.guestsNeeded; i++) {
        const g = wizard.guests[i];
        const bad = guestHasProblems(wizard, g, i);
        const cur = i === wizard.openGuest;
        const num = wizard.guestNumber(i);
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
export function guestChairs(wizard) {
    const dots = wizard.guestDots;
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
