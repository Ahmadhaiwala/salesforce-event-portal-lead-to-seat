// Turns the event list into what the screens show: cards, filter chips, the details popup and the event banner.
import { festivalsOn } from 'c/eventFx';

export const MONTHS = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
export const LOW_SEATS = 5;
// The number part of a price for the dashed tag on an event card: 1999 -> "1,999" (Indian grouping), 0 -> free, no price -> nothing.
export function priceParts(price) {
    if (price === null || price === undefined) return { has: false, free: false, num: '' };
    const n = Number(price);
    if (n === 0) return { has: true, free: true, num: 'FREE' };
    return {
        has: true,
        free: false,
        num: n.toLocaleString('en-IN', { minimumFractionDigits: Number.isInteger(n) ? 0 : 2, maximumFractionDigits: 2 })
    };
}
// The price of one ticket as text, in rupees: "Free", "₹499", "₹1,499" or "₹1,499.50". Empty when the event has no price, so nothing is shown.
export function formatPrice(price) {
    if (price === null || price === undefined) return '';
    const n = Number(price);
    if (n === 0) return 'Free';
    return (
        '₹' +
        n.toLocaleString('en-IN', { minimumFractionDigits: Number.isInteger(n) ? 0 : 2, maximumFractionDigits: 2 })
    );
}
// which picture an event gets, from the hour it starts: morning, afternoon, evening or night
export function timePart(d) {
    const hr = d ? d.getHours() : 17;
    return hr >= 5 && hr < 11
        ? 'morning'
        : hr >= 11 && hr < 16
          ? 'afternoon'
          : hr >= 16 && hr < 20
            ? 'evening'
            : 'night';
}
// the greeting and the line shown over the event picture on a computer, for each time of day
export const SCENE_WORDS = {
    morning: { greeting: 'Good morning', quote: 'The sun is up, and so are the ideas.' },
    afternoon: { greeting: 'Good afternoon', quote: 'Bring your curiosity. We\u2019ll bring the afternoon.' },
    evening: { greeting: 'Good evening', quote: 'Where the sun sets, the stories begin.' },
    night: { greeting: 'Tonight', quote: 'Under the stars, ideas shine brighter.' }
};

// ---------- event page: filters and cards ----------
export function pastelOf(name) {
    return ['c-lav', 'c-mint', 'c-pink', 'c-but'][hueOf(name) % 4];
}

export function hueOf(name) {
    let n = 0;
    const s = name || '';
    for (let i = 0; i < s.length; i++) {
        n = (n * 31 + s.charCodeAt(i)) % 360;
    }
    return n;
}

export function dateKeyOf(e) {
    if (!e.startDate) return '';
    const d = new Date(e.startDate);
    return (
        d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0')
    );
}

// lavender/mint/... tone, label and seat text for an event
export function statusOf(e) {
    const left = e.seatsLeft || 0;
    if (e.state === 'OPEN') return left <= LOW_SEATS ? 'almost' : 'open';
    return e.state === 'REQUEST' ? 'approval' : 'interest';
}

// does this event pass the status chip that is on?
export function statusMatch(statusFilter, e) {
    const s = statusOf(e);
    return statusFilter === 'all' || (statusFilter === 'open' ? s === 'open' || s === 'almost' : s === statusFilter);
}

// one chip per event date; the glass fills with water in proportion to how many events that day has
export function dateChips(wizard) {
    const byKey = {};
    const list = [];
    wizard.events.forEach((e) => {
        const key = dateKeyOf(e);
        if (!key) return;
        if (!byKey[key]) {
            const d = new Date(e.startDate);
            byKey[key] = {
                key,
                t: d.getTime(),
                y: d.getFullYear(),
                mi: d.getMonth(),
                dn: d.getDate(),
                mon: MONTHS[d.getMonth()],
                day: String(d.getDate()).padStart(2, '0'),
                n: 0
            };
            list.push(byKey[key]);
        }
        byKey[key].n += 1;
    });
    // a full glass is the busiest day, but a few events never fill it to the brim
    const top = Math.max(4, ...list.map((c) => c.n));
    const fests = {};
    return list
        .sort((x, y) => x.t - y.t)
        .map((c) => {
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
                cls: 'dc' + (c.key === wizard.selectedDate ? ' on' : ''),
                wcls: 'wt ' + (pct <= 30 ? 'lv1' : pct <= 70 ? 'lv2' : 'lv3'),
                wstyle: 'height:' + pct + '%;--p:' + pct / 100,
                fest: fl.length > 0,
                tip: festText ? festText + ' - ' + countText : countText,
                aria: c.mon + ' ' + c.dn + ': ' + countText + (festText ? ', ' + festText : '')
            };
        });
}

export function statusChips(wizard) {
    const inDate = wizard.events.filter((e) => !wizard.selectedDate || dateKeyOf(e) === wizard.selectedDate);
    const count = (fn) => inDate.filter(fn).length;
    const defs = [
        ['all', 'All', inDate.length],
        ['open', 'Seats available', count((e) => ['open', 'almost'].includes(statusOf(e)))],
        ['almost', 'Almost full', count((e) => statusOf(e) === 'almost')],
        ['approval', 'Needs approval', count((e) => statusOf(e) === 'approval')],
        ['interest', 'Interest list', count((e) => statusOf(e) === 'interest')]
    ];
    return defs.map(([key, label, n]) => ({
        key,
        label,
        count: n,
        isAll: key === 'all',
        isOpen: key === 'open',
        isAlmost: key === 'almost',
        isApproval: key === 'approval',
        isInterest: key === 'interest',
        cls: 'ch tm st st-' + key + (key === wizard.statusFilter ? ' on' : '')
    }));
}

// time-of-day chips: Morning / Afternoon / Evening / Night (same rule as the event picture)
export function timeChips(wizard) {
    const base = wizard.events
        .filter((e) => !wizard.selectedDate || dateKeyOf(e) === wizard.selectedDate)
        .filter((e) => statusMatch(wizard.statusFilter, e));
    const n = (k) => base.filter((e) => timePart(e.startDate ? new Date(e.startDate) : null) === k).length;
    const defs = [
        ['all', 'Any time', base.length, ''],
        ['morning', 'Morning', n('morning'), 'Before 11 AM'],
        ['afternoon', 'Afternoon', n('afternoon'), '11 AM to 4 PM'],
        ['evening', 'Evening', n('evening'), '4 PM to 8 PM'],
        ['night', 'Night', n('night'), 'After 8 PM']
    ];
    return defs.map(([key, label, count, hint]) => ({
        key,
        label,
        count,
        hint,
        isAll: key === 'all',
        isMorning: key === 'morning',
        isAfternoon: key === 'afternoon',
        isEvening: key === 'evening',
        isNight: key === 'night',
        cls: ['ch', 'tm', key === 'all' ? 'tm-any' : 'tm-' + key]
            .concat(key === wizard.timeFilter ? ['on'] : [])
            .join(' ')
    }));
}

export function filterSummary(wizard) {
    const parts = [];
    if (wizard.selectedDate !== null) {
        const d = wizard.dateChips.find((c) => c.key === wizard.selectedDate);
        parts.push(d ? d.mon + ' ' + Number(d.day) : wizard.selectedDate);
    }
    if (wizard.statusFilter !== 'all') {
        const s = wizard.statusChips.find((c) => c.key === wizard.statusFilter);
        if (s) {
            parts.push(s.label);
        }
    }
    if (wizard.timeFilter !== 'all') {
        const t = wizard.timeChips.find((c) => c.key === wizard.timeFilter);
        if (t) {
            parts.push(t.label);
        }
    }
    return parts.join(' \u00B7 ');
}

// events per day, e.g. { '2026-12-12': 2 }
export function eventDayCounts(wizard) {
    const counts = {};
    wizard.events.forEach((e) => {
        const key = dateKeyOf(e);
        if (key) counts[key] = (counts[key] || 0) + 1;
    });
    return counts;
}

export function cards(wizard) {
    const q = wizard.query.trim().toLowerCase();
    return wizard.events
        .filter((e) => !wizard.selectedDate || dateKeyOf(e) === wizard.selectedDate)
        .filter((e) => statusMatch(wizard.statusFilter, e))
        .filter(
            (e) =>
                wizard.timeFilter === 'all' ||
                timePart(e.startDate ? new Date(e.startDate) : null) === wizard.timeFilter
        )
        .filter((e) => !q || (e.name || '').toLowerCase().includes(q) || (e.tagline || '').toLowerCase().includes(q))
        .map((e) => {
            const d = e.startDate ? new Date(e.startDate) : null;
            const left = e.seatsLeft || 0;
            const s = statusOf(e);
            const hue = hueOf(e.name);
            const photoStyle = e.imageUrl
                ? 'background-image:url("' + String(e.imageUrl).replace(/"/g, '%22') + '")'
                : '';
            const dot = { open: '#2E8B57', almost: '#E0A100', approval: '#D9373A', interest: '#1E6BE6' }[s];
            const seatText =
                s === 'open' || s === 'almost'
                    ? (s === 'almost' ? 'Only ' : '') + left + (left === 1 ? ' seat left' : ' seats left')
                    : s === 'approval'
                      ? 'Full · request a spot'
                      : 'Full · interest list';
            return {
                id: e.id,
                name: e.name,
                tagline: e.tagline || '',
                day: d ? String(d.getDate()).padStart(2, '0') : '--',
                mon: d ? MONTHS[d.getMonth()] : '',
                pillText: d
                    ? String(d.getDate()).padStart(2, '0') +
                      ' ' +
                      MONTHS[d.getMonth()] +
                      ' · ' +
                      d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
                    : '',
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
                priceCls:
                    'ptag' +
                    (priceParts(e.ticketPrice).free ? ' free' : '') +
                    (s === 'approval' || s === 'interest' ? ' dim' : ''),
                // bottom left of the card: a stamp (OPEN green, ALMOST FULL amber, SOLD OUT red) with one line under it:
                // the seats left, or what can still be done on a full event, and a Details link
                statusClass: 'bstat ' + s,
                stampText: s === 'approval' || s === 'interest' ? 'SOLD OUT' : s === 'almost' ? 'ALMOST FULL' : 'OPEN',
                stampClass: 'sbstamp bstamp ' + s,
                noteText:
                    s === 'approval'
                        ? 'You can ask for a spot'
                        : s === 'interest'
                          ? 'Join the interest list'
                          : s === 'almost'
                            ? 'Only ' + left + (left === 1 ? ' seat left' : ' seats left')
                            : left + (left === 1 ? ' seat left' : ' seats left'),
                chipTitle: seatText,
                ctaLabel: {
                    open: 'Book now',
                    almost: 'Book now',
                    approval: 'Request a spot',
                    interest: 'Join the list'
                }[s],
                dotStyle: 'background:' + dot,
                photoStyle,
                hasPhoto: !!e.imageUrl,
                initial: (e.name || '?').trim().charAt(0).toUpperCase(),
                cssClass:
                    'b2 ' +
                    pastelOf(e.name) +
                    (e.imageUrl ? ' hasimg' : '') +
                    (priceParts(e.ticketPrice).has ? ' priced' : '') +
                    (e.id === wizard.selectedEventId ? ' sel' : '')
            };
        });
}

// Event details popup
export function detailsEvent(wizard) {
    const e = wizard.events.find((x) => x.id === wizard.detailsId);
    if (!e) return null;
    const d = e.startDate ? new Date(e.startDate) : null;
    const s = statusOf(e);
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
            ? [
                  d.toLocaleDateString([], { weekday: 'short' }),
                  d.toLocaleDateString([], { day: 'numeric', month: 'short', year: 'numeric' }),
                  d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
              ]
                  .join(' \u00B7 ')
                  .toUpperCase()
            : '',
        heroClass: 'dhero ' + pastelOf(e.name) + (price.has ? ' priced' : ''),
        hasPrice: price.has,
        priceFree: price.free,
        priceNotFree: price.has && !price.free,
        priceNum: price.num,
        // a full event shows the SOLD OUT stamp; an open one shows how many seats are left
        soldOut: e.state !== 'OPEN',
        chipClass: 'chip chip-' + s,
        seats: left + (left === 1 ? ' seat left' : ' seats left'),
        note:
            e.state === 'OPEN'
                ? (e.maxSeats > 0 ? left + ' of ' + e.maxSeats + ' seats left. ' : '') +
                  'Your seats are held as soon as you book.'
                : e.state === 'REQUEST'
                  ? 'This event is full, but you can ask for a spot. A person will decide on your request.'
                  : 'This event is full. Join the interest list and we will email you if a seat opens up.',
        noteClass: 'dnote ' + (e.state === 'OPEN' ? 'open' : e.state === 'REQUEST' ? 'req' : 'int'),
        hasPhoto: !!e.imageUrl,
        photoStyle: e.imageUrl ? 'background-image:url("' + String(e.imageUrl).replace(/"/g, '%22') + '")' : ''
    };
}

// The event the visitor picked: a small strip on top of the booking screens, and a card beside the forms.
export function eventBar(wizard) {
    const e = wizard.selectedEvent;
    if (!e) return null;
    const d = e.startDate ? new Date(e.startDate) : null;
    const hue = hueOf(e.name);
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
            ? d.toLocaleDateString([], { day: '2-digit', month: 'short', year: 'numeric' }) +
              ', ' +
              d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
            : '',
        seats:
            e.state === 'OPEN'
                ? left + (left === 1 ? ' seat left' : ' seats left')
                : e.state === 'REQUEST'
                  ? 'Full \u00B7 request a spot'
                  : 'Full \u00B7 interest list',
        photoStyle: e.imageUrl ? 'background-image:url("' + String(e.imageUrl).replace(/"/g, '%22') + '")' : '',
        hasPhoto: !!e.imageUrl,
        initial: (e.name || '?').trim().charAt(0).toUpperCase(),
        bgClass: 'evcard ' + pastelOf(e.name),
        dotStyle:
            'background:' +
            { open: '#2E8B57', almost: '#E0A100', approval: '#D9373A', interest: '#1E6BE6' }[statusOf(e)],
        // the banner on the seat step: the event in its own colour, with the description and a few facts
        bannerClass: 'sbanner ' + pastelOf(e.name),
        description: e.description || e.tagline || '',
        dateClass: 's3date ' + pastelOf(e.name),
        weekday: d ? d.toLocaleDateString([], { weekday: 'short' }).toUpperCase() : '',
        day: d ? String(d.getDate()).padStart(2, '0') : '--',
        mon: d ? MONTHS[d.getMonth()] : '',
        timeText: d ? d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) : '',
        // the three columns under the description: time, seats in total, price of one ticket
        seatsTotalText: e.maxSeats > 0 ? e.maxSeats + ' in total' : '',
        ticketText: formatPrice(e.ticketPrice),
        // an open event shows a ring (the share of seats still free) with the count inside; a full one shows a
        // SOLD OUT stamp (and says what can still be done)
        ringClass: 'sbring ' + statusOf(e),
        ringStyle:
            'stroke-dasharray:94.25;stroke-dashoffset:' +
            (94.25 * (1 - (e.maxSeats > 0 ? Math.min(1, left / e.maxSeats) : 1))).toFixed(1),
        leftNum: String(left),
        leftWord: left === 1 ? 'seat left' : 'seats left',
        bookedText: e.maxSeats > 0 ? Math.max(0, e.maxSeats - left) + ' of ' + e.maxSeats + ' already booked' : '',
        soldOut: e.state !== 'OPEN',
        soldOutNote: e.state === 'REQUEST' ? 'Ask for a spot and a person will decide' : 'Join the interest list',
        statusChipClass: 'chip chip-' + statusOf(e)
    };
}

// "Trending": a hidden hype score (0 to 100, minus 5 if the event needs special approval) ranks the events that can still be joined; the top 4 are shown.
//   booked   = people registered / total seats                (how much demand there is)
//   urgency  = 1 / (1 + days left / 14)                       (1 today, 0.5 in two weeks, 0.2 in two months)
//   score    = 100 * (0.6 * booked + 0.4 * urgency)
// Events with empty seats always come before full ones that only take special requests. Ties go to the sooner event.
export function sideEvents(wizard) {
    const now = Date.now();
    return (
        wizard.events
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
                const daysText =
                    days < 1 ? 'today' : Math.round(days) === 1 ? '1 day left' : Math.round(days) + ' days left';
                return {
                    id: e.id,
                    name: e.name,
                    day: start ? String(start.getDate()).padStart(2, '0') : '--',
                    month: start ? MONTHS[start.getMonth()] : '',
                    start: start ? start.getTime() : 0,
                    score,
                    hasSeats: left > 0,
                    detail:
                        (left > 0 ? left + (left === 1 ? ' seat left' : ' seats left') : 'Full · Request a spot') +
                        ' · ' +
                        daysText,
                    tag: left > 0 ? 'Seats available' : 'Needs approval',
                    tagClass: 'hype ' + (left > 0 ? 'hype-open' : 'hype-approval')
                };
            })
            // 1) events with empty seats first, 2) then full ones that take special requests; the score ranks within each group
            .sort((a, b) => Number(b.hasSeats) - Number(a.hasSeats) || b.score - a.score || a.start - b.start)
            .slice(0, 4)
    );
}
