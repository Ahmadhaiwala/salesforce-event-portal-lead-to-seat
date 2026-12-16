import { LightningElement, api } from 'lwc';
import searchFaq from '@salesforce/apex/FaqService.search';
import createSupportCase from '@salesforce/apex/SupportCaseService.createCase';

const TOPICS = ['Payment', 'Booking change', 'Seat', 'Login', 'Website problem', 'Event question', 'Other'];
// problems that are about a booking: the visitor can add the registration number from their ticket
const REF_TOPICS = ['Payment', 'Booking change', 'Seat', 'Event question'];
const EMAIL_PATTERN = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$/;

// The articles are written by our own staff in the Knowledge tab, but strip anything that could run code anyway.
function clean(html) {
    return String(html || '')
        .replace(/<\s*(script|style|iframe|object|embed)[\s\S]*?<\s*\/\s*\1\s*>/gi, '')
        .replace(/\son\w+\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)/gi, '')
        .replace(/javascript:/gi, '');
}

// "Help" on the first page: answers first, then a message form that makes a support case.
// The answers come from the Knowledge articles ticked for the public channel (FaqService). While a visitor types their
// message, matching answers are offered, so many never need to send it. The case is made by SupportCaseService. For topics about a
// booking (payment, booking change, seat, event question) the visitor can add their registration number, which links the
// case to the booking when it is theirs (a problem is not always about a ticket, so it is optional); the visit pass from the security check is needed to send.
// Events: close (the visitor closed the panel).
export default class HelpCenter extends LightningElement {
    @api visitPass;
    @api email = '';
    @api name = '';

    query = '';
    articles = [];
    loading = true;
    loadFailed = false;
    openId = '';

    formEmail = '';
    formName = '';
    topic = '';
    regRef = '';
    message = '';
    suggestions = [];
    busy = false;
    error = '';
    done = '';

    searchTimer;
    suggestTimer;
    searchSeq = 0;
    suggestSeq = 0;

    connectedCallback() {
        this.formEmail = this.email || '';
        this.formName = this.name || '';
        this.runSearch('');
    }

    disconnectedCallback() {
        clearTimeout(this.searchTimer);
        clearTimeout(this.suggestTimer);
    }

    renderedCallback() {
        // fill the open answer with its text (it is HTML, so it is set on the element, not through the template)
        if (!this.openId) return;
        const host = this.template.querySelector('[data-ans="' + this.openId + '"]');
        const art = this.articles.find((a) => a.id === this.openId);
        if (host && art && host.dataset.filled !== this.openId) {
            host.innerHTML = clean(art.answer);
            host.dataset.filled = this.openId;
        }
    }

    // ---------- answers ----------
    async runSearch(term) {
        const seq = ++this.searchSeq;
        this.loading = true;
        try {
            const found = (await searchFaq({ term })) || [];
            if (seq !== this.searchSeq) return;
            this.articles = found;
            this.loadFailed = false;
        } catch (e) {
            if (seq !== this.searchSeq) return;
            this.articles = [];
            this.loadFailed = true;
        } finally {
            if (seq === this.searchSeq) this.loading = false;
        }
    }

    handleQuery(event) {
        this.query = event.target.value;
        clearTimeout(this.searchTimer);
        this.searchTimer = setTimeout(() => {
            this.openId = '';
            this.runSearch(this.query.trim());
        }, 300);
    }

    handleToggle(event) {
        const id = event.currentTarget.dataset.id;
        this.openId = this.openId === id ? '' : id;
    }

    get noResults() { return !this.loading && !this.loadFailed && this.articles.length === 0; }

    // blank search: grouped by category; with words: one list of best matches
    get groups() {
        const searching = this.query.trim().length > 0;
        const make = (a) => {
            const open = a.id === this.openId;
            return { id: a.id, title: a.title, isOpen: open, expanded: open ? 'true' : 'false', cls: open ? 'item open' : 'item' };
        };
        if (searching) {
            return [{ name: 'Best matches', items: this.articles.map(make) }];
        }
        const byName = new Map();
        this.articles.forEach((a) => {
            const name = a.category || 'General';
            if (!byName.has(name)) byName.set(name, []);
            byName.get(name).push(make(a));
        });
        return Array.from(byName.entries()).map(([name, items]) => ({ name, items }));
    }

    // ---------- the message ----------
    handleEmail(event) { this.formEmail = event.target.value; this.error = ''; }
    handleName(event) { this.formName = event.target.value; }
    handleTopic(event) { this.topic = event.target.value; this.error = ''; }
    handleRef(event) { this.regRef = event.target.value; this.error = ''; }

    handleMessage(event) {
        this.message = event.target.value;
        this.error = '';
        clearTimeout(this.suggestTimer);
        const text = this.message.trim();
        if (text.length < 12) {
            this.suggestions = [];
            return;
        }
        this.suggestTimer = setTimeout(async () => {
            const seq = ++this.suggestSeq;
            try {
                const found = (await searchFaq({ term: text })) || [];
                if (seq === this.suggestSeq && found.length) {
                    this.suggestions = found.slice(0, 3).map((a) => ({ id: a.id, title: a.title }));
                } else if (seq === this.suggestSeq) {
                    this.suggestions = [];
                }
            } catch (e) {
                this.suggestions = [];
            }
        }, 600);
    }

    // a suggested answer: show it in the list above
    handleSuggestion(event) {
        const id = event.currentTarget.dataset.id;
        this.query = '';
        this.openId = id;
        this.runSearch('').then(() => {
            const bd = this.template.querySelector('.bd');
            if (bd) bd.scrollTop = 0;
        });
    }

    get showRef() { return REF_TOPICS.includes(this.topic); }
    get hasSuggestions() { return this.suggestions.length > 0; }
    get hasError() { return !!this.error; }
    get hasDone() { return !!this.done; }
    get sendLabel() { return this.busy ? 'Sending...' : 'Send message'; }
    get topicOptions() {
        return [{ value: '', label: 'Choose a topic', selected: !this.topic }].concat(
            TOPICS.map((v) => ({ value: v, label: v, selected: v === this.topic }))
        );
    }

    async handleSend() {
        if (this.busy) return;
        const email = (this.formEmail || '').trim();
        if (!EMAIL_PATTERN.test(email)) { this.error = 'Enter a valid email address.'; return; }
        if (!this.topic) { this.error = 'Choose what your message is about.'; return; }
        if ((this.message || '').trim().length < 5) { this.error = 'Tell us a little more about the problem.'; return; }
        // the registration number is optional, and only sent for topics that are about a booking
        const ref = this.showRef ? (this.regRef || '').trim() : '';
        if (ref && !/^[A-Za-z0-9._\-\/ ]{3,40}$/.test(ref)) { this.error = 'The registration number looks wrong. Copy it from your ticket, or leave it empty.'; return; }
        this.busy = true;
        this.error = '';
        try {
            const res = await createSupportCase({
                input: { email, name: this.formName, topic: this.topic, message: this.message, ref: ref || null },
                visitPass: this.visitPass
            });
            this.done = 'Message sent. Your case number is ' + res.caseNumber + '. We will reply by email to ' + email + '.';
            this.message = '';
            this.regRef = '';
            this.suggestions = [];
        } catch (e) {
            this.error = (e && e.body && e.body.message) || (e && e.message) || 'We could not send your message. Please try again.';
        } finally {
            this.busy = false;
        }
    }

    // ---------- the panel ----------
    handleClose() { this.dispatchEvent(new CustomEvent('close')); }
    stopClick(event) { event.stopPropagation(); }
    handleKey(event) { if (event.key === 'Escape') this.handleClose(); }
}
