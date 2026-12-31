// The date picker popup of the registration wizard.
//   in:  day-counts     events per day, e.g. { '2026-12-12': 2 }
//        selected-date  the day the list is filtered by ('YYYY-MM-DD'), or null
//   out: "pick"  event.detail.date is the chosen day, or null for all dates
//        "close"
import { LightningElement, api } from 'lwc';
import {
    festivalsOn,
    nextFestival,
    festivalDate,
    sceneFor,
    FxPainter,
    unlockAudio,
    setSoundOn,
    sfx,
    REPLAY_PATH
} from 'c/eventFx';

export default class EventCalendar extends LightningElement {
    @api dayCounts = {};
    @api selectedDate = null;

    calYear = 0;
    calMonthIdx = 0;
    calSel = null; // 'YYYY-MM-DD' of the day being previewed in the calendar (it is applied with the button)
    calWhich = 0; // which festival is playing when a day has more than one
    calDir = 0; // which way the month slides: -1, 0 or 1
    calLeave = null; // the month that is sliding out: { y, m, dir }
    calFocusDay = 1; // the day that takes the Tab stop and arrow keys
    calFocusPending = false;
    calSound = true;
    calFlip = false; // April Fools' Day turns the calendar upside down for a moment
    calNight = false; // a dark festival scene is showing, so the text turns light
    calScenes = []; // card backgrounds; the older one stays underneath while the new one fades in
    calTouring = false;
    calTourId = 0;
    calPainter = null;
    calSceneSeq = 0;
    calTimers = [];
    calLeaveTimer = 0;

    // start on the month of the picked date, else the month of the first event, else this month
    connectedCallback() {
        const now = new Date();
        const first = Object.keys(this.dayCounts).sort()[0];
        const day = this.selectedDate || first;
        const start = day ? new Date(day + 'T00:00:00') : now;
        this.calYear = start.getFullYear();
        this.calMonthIdx = start.getMonth();
        const here = this.calYear === now.getFullYear() && this.calMonthIdx === now.getMonth();
        this.calSel =
            this.selectedDate || (here ? this.calKey(now.getFullYear(), now.getMonth(), now.getDate()) : null);
        this.calFocusDay = this.calSel ? Number(this.calSel.slice(8)) : 1;
        try {
            this.calSound = window.localStorage.getItem('eventFxSound') !== 'off';
        } catch (e) {
            this.calSound = true;
        }
        setSoundOn(this.calSound);
        this.applyCalScene();
    }

    renderedCallback() {
        this.syncCalFx();
        this.focusCalDay();
    }

    disconnectedCallback() {
        this.disposeCalFx();
    }

    pick(date) {
        this.dispatchEvent(new CustomEvent('pick', { detail: { date } }));
    }

    close() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    stopClick(event) {
        event.stopPropagation();
    }

    // earliest and latest month that has an event, as year * 12 + month, so the arrows stop there
    get calBounds() {
        const keys = Object.keys(this.dayCounts).sort();
        if (!keys.length) return null;
        const month = (key) => Number(key.slice(0, 4)) * 12 + Number(key.slice(5, 7)) - 1;
        return { min: month(keys[0]), max: month(keys[keys.length - 1]) };
    }

    // the arrows run from the earliest month with an event (or this month) to a year ahead (or the last event month),
    // so festivals can be browsed too
    get calRange() {
        const now = new Date();
        const here = now.getFullYear() * 12 + now.getMonth();
        const b = this.calBounds;
        return { min: b ? Math.min(b.min, here) : here, max: Math.max(b ? b.max : here, here + 12) };
    }

    get calPrevDisabled() {
        return this.calYear * 12 + this.calMonthIdx <= this.calRange.min;
    }

    get calNextDisabled() {
        return this.calYear * 12 + this.calMonthIdx >= this.calRange.max;
    }

    get calWeekdays() {
        return ['S', 'M', 'T', 'W', 'T', 'F', 'S'].map((l, i) => ({ id: 'w' + i, label: l }));
    }

    get calSoundLabel() {
        return this.calSound ? 'Sound on' : 'Sound off';
    }

    get calSoundPressed() {
        return this.calSound ? 'true' : 'false';
    }

    get calReplayPath() {
        return REPLAY_PATH;
    }

    get calCardClass() {
        return 'calcard' + (this.calNight ? ' night' : '');
    }

    get calBodyClass() {
        return 'calbody' + (this.calFlip ? ' flip' : '');
    }

    get calTourLabel() {
        return this.calTouring ? 'Stop tour' : 'Tour the year';
    }

    calKey(y, m, d) {
        const pad = (n) => String(n).padStart(2, '0');
        return y + '-' + pad(m + 1) + '-' + pad(d);
    }

    // the cells of one month: the empty ones before the 1st, then a button per day
    calBuildCells(y, m, anim, focus) {
        const counts = this.dayCounts;
        const fests = festivalsOn(y, m);
        const lead = new Date(y, m, 1).getDay();
        const days = new Date(y, m + 1, 0).getDate();
        const now = new Date();
        const todayKey = this.calKey(now.getFullYear(), now.getMonth(), now.getDate());
        const names = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
        const months = [
            'January',
            'February',
            'March',
            'April',
            'May',
            'June',
            'July',
            'August',
            'September',
            'October',
            'November',
            'December'
        ];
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
                cls:
                    'cday' +
                    (wd === 0 || wd === 6 ? ' we' : '') +
                    (key === todayKey ? ' t' : '') +
                    (isSel ? ' s' : '') +
                    (anim ? ' dayin' : ''),
                style: anim ? 'animation-delay:' + (Math.floor(idx / 7) + (idx % 7)) * 14 + 'ms' : '',
                tabindex: d === focus ? '0' : '-1',
                aria: names[wd] + ' ' + d + ' ' + months[m] + ' ' + y + (said.length ? ', ' + said.join(', ') : ''),
                selected: isSel ? 'true' : 'false',
                hasDots: dots.length > 0,
                dots: dots.map((c, k) => ({
                    id: key + 'd' + k,
                    style: 'background:' + (isSel && !this.calNight ? '#FFFFFF' : c)
                }))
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
            bubStyle =
                'left:calc(' +
                (((idx % 7) + 0.5) / 7) * 100 +
                '% - var(--dsz) / 2);top:calc(var(--rowh) * ' +
                Math.floor(idx / 7) +
                ' + (var(--rowh) - var(--dsz)) / 2)';
            bubCls =
                'bub' + (p.y === now.getFullYear() && p.m === now.getMonth() && p.d === now.getDate() ? ' today' : '');
        }
        return { id, cls, bubCls, bubStyle, cells: this.calBuildCells(y, m, anim, focus) };
    }

    // the month sliding out stays on screen for a moment while the new one slides in
    get calMonthWrap() {
        const out = [];
        const lv = this.calLeave;
        if (lv)
            out.push(
                this.calWrap(
                    'L' + lv.y + '-' + lv.m,
                    'calmonth ' + (lv.dir > 0 ? 'outleft' : 'outright'),
                    lv.y,
                    lv.m,
                    false,
                    0
                )
            );
        const enter = this.calDir === 0 ? '' : this.calDir > 0 ? ' inright' : ' inleft';
        out.push(
            this.calWrap(
                'C' + this.calYear + '-' + this.calMonthIdx,
                'calmonth' + enter,
                this.calYear,
                this.calMonthIdx,
                this.calDir !== 0,
                this.calFocusDay
            )
        );
        return out;
    }

    // the month name and year, swapping with a small slide
    get calTitleWrap() {
        const name = (y, m) => new Date(y, m, 1).toLocaleDateString([], { month: 'long' });
        const out = [];
        const lv = this.calLeave;
        if (lv)
            out.push({
                id: 'L' + lv.y + '-' + lv.m,
                cls: 'calh ' + (lv.dir > 0 ? 'hoverup' : 'hoverdown'),
                month: name(lv.y, lv.m),
                year: String(lv.y)
            });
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
        const away =
            this.calYear !== now.getFullYear() ||
            this.calMonthIdx !== now.getMonth() ||
            this.calSel !== this.calKey(now.getFullYear(), now.getMonth(), now.getDate());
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

    get calHasSel() {
        return !!this.calSel;
    }

    get calPanelWrap() {
        return [{ id: (this.calSel || 'none') + ':' + this.calWhich }];
    }

    get calSelDay() {
        return this.calSelParts ? String(this.calSelParts.d) : '';
    }

    get calSelDayStyle() {
        return this.calMoment ? 'color:' + this.calMoment.color : '';
    }

    get calSelSub() {
        const p = this.calSelParts;
        if (!p) return '';
        const names = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
        const months = [
            'January',
            'February',
            'March',
            'April',
            'May',
            'June',
            'July',
            'August',
            'September',
            'October',
            'November',
            'December'
        ];
        return names[new Date(p.y, p.m, p.d).getDay()] + ', ' + months[p.m] + ' ' + p.y;
    }

    get calMomentExtra() {
        return this.calSelList.length > 1 ? '+' + (this.calSelList.length - 1) : '';
    }

    get calMomentIconStyle() {
        return this.calMoment ? 'color:' + this.calMoment.color : '';
    }

    get calSelEventCount() {
        return this.calSel ? this.dayCounts[this.calSel] || 0 : 0;
    }

    get calSelHasEvents() {
        return this.calSelEventCount > 0;
    }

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
        Array.from(list.keys())
            .sort((a, b) => a - b)
            .forEach((d) => {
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

    get calNoChips() {
        return this.calChips.length === 0;
    }

    // make the painter once the canvases have been drawn
    syncCalFx() {
        if (this.calPainter) return;
        const front = this.template.querySelector('.calfront');
        const back = this.template.querySelector('.calback');
        const host = this.template.querySelector('.calcard');
        if (front && back && host) {
            this.calPainter = new FxPainter(front, back, host, (on) => {
                this.calFlip = on;
            });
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
        this.calTimers.push(
            setTimeout(() => {
                this.calScenes = this.calScenes.slice(-1);
            }, 1000)
        );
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
        this.calLeaveTimer = setTimeout(() => {
            this.calLeave = null;
        }, 320);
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
        try {
            window.localStorage.setItem('eventFxSound', this.calSound ? 'on' : 'off');
        } catch (e) {
            /* storage blocked: the choice just is not remembered */
        }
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
        const wait = (ms) =>
            new Promise((resolve) => {
                setTimeout(resolve, ms);
            });
        const alive = () => id === this.calTourId;
        const y0 = new Date().getFullYear();
        const stops = [
            ['Christmas Day', y0, 6500],
            ["New Year's Eve", y0, 7000],
            ['Lunar New Year', y0 + 1, 5500],
            ['Holi', y0 + 1, 4500],
            ['Eid al-Fitr', y0 + 1, 5500],
            ['Easter', y0 + 1, 5000],
            ['Songkran', y0 + 1, 4500],
            ['Mid-Autumn Festival', y0 + 1, 5500],
            ['Diwali', y0 + 1, 6000],
            ['Hanukkah begins', y0 + 1, 5500]
        ];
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
        this.pick(this.calSel);
    }

    handleCalAll() {
        this.pick(null);
    }
}
