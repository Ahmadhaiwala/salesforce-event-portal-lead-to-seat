import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getDesk from '@salesforce/apex/ApprovalDeskController.getDesk';
import decide from '@salesforce/apex/ApprovalDeskController.decide';

const LONG_WAIT_DAYS = 2;

export default class ApprovalDesk extends NavigationMixin(LightningElement) {
    desk;
    loading = true;
    errorText;
    busyId;
    comments = {};

    longWaitDays = LONG_WAIT_DAYS;

    connectedCallback() {
        this.load();
    }

    refresh() {
        this.load();
    }

    async load() {
        this.loading = true;
        this.errorText = undefined;
        try {
            this.desk = await getDesk();
        } catch (e) {
            this.errorText = this.messageOf(e);
        } finally {
            this.loading = false;
        }
    }

    get hasLate() {
        return this.desk && this.desk.longWaitCount > 0 ? 'late' : 'ok';
    }

    get waitingLabel() {
        return 'Waiting for you (' + (this.desk ? this.desk.waitingCount : 0) + ')';
    }

    get decidedLabel() {
        return 'Decided (' + (this.desk ? this.desk.decided.length : 0) + ')';
    }

    get noWaiting() {
        return this.desk && this.desk.waiting.length === 0;
    }

    get noDecided() {
        return this.desk && this.desk.decided.length === 0;
    }

    get waitingRows() {
        if (!this.desk) {
            return [];
        }
        return this.desk.waiting.map((r) => ({
            ...r,
            busy: this.busyId === r.workitemId,
            eventStartText: r.eventStart ? this.dateText(r.eventStart) : '',
            seatsText: (r.seats || 1) + (r.seats === 1 || !r.seats ? ' seat' : ' seats'),
            seatsLeftText: (r.seatsLeft || 0) + ' left on the event',
            amountText: r.amount ? 'Rs ' + Number(r.amount).toLocaleString('en-IN') : 'Free',
            waitText: this.waitText(r),
            waitClass: r.longWait ? 'slds-text-color_error' : 'slds-text-color_weak'
        }));
    }

    get decidedRows() {
        if (!this.desk) {
            return [];
        }
        return this.desk.decided.map((d, i) => ({
            ...d,
            key: d.bookingId + '-' + i,
            outcomeText: d.approved ? 'Approved' : 'Rejected',
            badgeClass: d.approved ? 'slds-theme_success' : 'slds-theme_error',
            byText: (d.decidedBy ? 'by ' + d.decidedBy + ', ' : '') + (d.decidedAt ? this.dateText(d.decidedAt) : ''),
            statusText: d.approved ? this.approvedStatus(d) : ''
        }));
    }

    approvedStatus(d) {
        if (d.stage === 'Quote Sent') {
            return 'waiting for payment';
        }
        if (d.stage === 'Closed Won - Paid') {
            return 'paid';
        }
        if (d.stage === 'Closed Lost') {
            return 'payment link ran out';
        }
        return '';
    }

    waitText(r) {
        if (r.daysWaiting <= 0) {
            return 'Asked today';
        }
        return 'Waiting ' + r.daysWaiting + (r.daysWaiting === 1 ? ' day' : ' days');
    }

    dateText(value) {
        return new Date(value).toLocaleString('en-IN', {
            day: 'numeric',
            month: 'short',
            year: 'numeric',
            hour: 'numeric',
            minute: '2-digit'
        });
    }

    handleComment(event) {
        this.comments = { ...this.comments, [event.target.dataset.id]: event.target.value };
    }

    approve(event) {
        this.send(event.target.dataset.id, true);
    }

    reject(event) {
        this.send(event.target.dataset.id, false);
    }

    async send(workitemId, approve) {
        if (this.busyId) {
            return;
        }
        this.busyId = workitemId;
        try {
            const message = await decide({ workitemId, approve, comments: this.comments[workitemId] });
            this.toast(approve ? 'Approved' : 'Rejected', message, 'success');
            delete this.comments[workitemId];
        } catch (e) {
            this.toast('Could not save the decision', this.messageOf(e), 'error');
        } finally {
            this.busyId = undefined;
            await this.load();
        }
    }

    openBooking(event) {
        event.preventDefault();
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: event.target.dataset.id, objectApiName: 'Opportunity', actionName: 'view' }
        });
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    messageOf(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';
    }
}
