import { LightningElement, api } from 'lwc';
import getTimers from '@salesforce/apex/SupportMilestoneController.getTimers';

const LABELS = {
    'First Response to Customer': 'First response',
    'Resolve Case': 'Resolution'
};
const REFRESH_MS = 60000; // fetch again: the due time moves when the clock stops and starts
const TICK_MS = 15000; // redraw the countdown

// "45 min", "2 h 5 min", "1 d 3 h"
function span(totalMinutes) {
    const m = Math.max(0, Math.round(totalMinutes));
    if (m < 60) return m + ' min';
    if (m < 60 * 24) {
        const h = Math.floor(m / 60);
        const r = m % 60;
        return h + ' h' + (r ? ' ' + r + ' min' : '');
    }
    const d = Math.floor(m / 1440);
    const h = Math.floor((m % 1440) / 60);
    return d + ' d' + (h ? ' ' + h + ' h' : '');
}

export default class SupportMilestones extends LightningElement {
    @api recordId;

    data;
    error;
    now = Date.now();
    refreshTimer;
    tickTimer;

    connectedCallback() {
        this.load();
        this.refreshTimer = setInterval(() => this.load(), REFRESH_MS);
        this.tickTimer = setInterval(() => {
            this.now = Date.now();
        }, TICK_MS);
    }

    disconnectedCallback() {
        clearInterval(this.refreshTimer);
        clearInterval(this.tickTimer);
    }

    async load() {
        try {
            this.data = await getTimers({ caseId: this.recordId });
            this.error = undefined;
            this.now = Date.now();
        } catch (e) {
            this.error = (e && e.body && e.body.message) || 'The timers could not be loaded.';
        }
    }

    get hasTimers() {
        return !!this.data && this.data.timers.length > 0;
    }
    get noTimers() {
        return !!this.data && this.data.timers.length === 0;
    }
    get paused() {
        return !!this.data && this.data.paused;
    }

    get cards() {
        if (!this.data) return [];
        return this.data.timers.map((t) => {
            const label = LABELS[t.name] || t.name;
            const target = t.targetMinutes != null ? span(t.targetMinutes) : '';
            const card = { key: t.name, label, target: 'Target ' + target };
            if (t.isCompleted) {
                const took = t.elapsedMinutes != null ? span(t.elapsedMinutes) : '';
                const missed = t.isViolated;
                card.badge = missed ? 'Missed' : 'Met';
                card.badgeClass = missed ? 'slds-badge slds-theme_error' : 'slds-badge slds-theme_success';
                card.line = (t.name === 'Resolve Case' ? 'Closed in ' : 'Answered in ') + took;
                card.lineClass = 'slds-text-heading_small';
                return card;
            }
            if (!t.targetDate) {
                card.badge = 'Running';
                card.badgeClass = 'slds-badge';
                card.line = 'Waiting for the clock';
                card.lineClass = 'slds-text-heading_small';
                return card;
            }
            const due = new Date(t.targetDate).getTime();
            const left = Math.round((due - this.now) / 60000);
            const total = t.targetMinutes || 0;
            if (this.data.paused) {
                card.badge = 'Paused';
                card.badgeClass = 'slds-badge slds-badge_lightest';
                card.line = 'Clock stopped: waiting on the customer';
                card.lineClass = 'slds-text-heading_small';
            } else if (left < 0) {
                card.badge = 'Overdue';
                card.badgeClass = 'slds-badge slds-theme_error';
                card.line = 'Overdue by ' + span(-left);
                card.lineClass = 'slds-text-heading_small slds-text-color_error';
            } else {
                const soon = left <= Math.max(15, total * 0.25);
                card.badge = soon ? 'Due soon' : 'On track';
                card.badgeClass = soon ? 'slds-badge slds-theme_warning' : 'slds-badge slds-theme_success';
                card.line = 'Due in ' + span(left);
                card.lineClass = 'slds-text-heading_small' + (soon ? ' slds-text-color_error' : '');
            }
            card.due = 'by ' + new Date(t.targetDate).toLocaleString('en-IN', { dateStyle: 'medium', timeStyle: 'short' });
            return card;
        });
    }
}
