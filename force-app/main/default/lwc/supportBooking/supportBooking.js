import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getSummary from '@salesforce/apex/SupportBookingController.getSummary';
import linkBooking from '@salesforce/apex/SupportBookingController.linkBooking';
import resendTicket from '@salesforce/apex/SupportBookingController.resendTicket';
import refund from '@salesforce/apex/SupportBookingController.refund';

const money = (v) => (v == null ? '' : 'Rs ' + Number(v).toLocaleString('en-IN', { maximumFractionDigits: 2 }));

export default class SupportBooking extends LightningElement {
    @api recordId;

    summary;
    loading = true;
    busy = false;
    error;
    notice;

    resendTo = '';
    alsoGuests = false;
    linkRef = '';

    refundPaymentId;
    refundReason = '';
    cancelBooking = true;

    connectedCallback() {
        this.load();
    }

    async load() {
        this.loading = true;
        try {
            this.summary = await getSummary({ caseId: this.recordId });
            // start the "send to" box on the email we have; the agent can correct it
            if (!this.resendTo) {
                this.resendTo = this.summary.attendeeEmail || this.summary.caseEmail || '';
            }
        } catch (e) {
            this.error = this.message(e);
        } finally {
            this.loading = false;
        }
    }

    // ---------- what the template shows ----------
    get hasBooking() {
        return !!(this.summary && this.summary.hasBooking);
    }
    get noBooking() {
        return !!this.summary && !this.summary.hasBooking;
    }
    get amountText() {
        return money(this.summary.amount);
    }
    get eventStartText() {
        return this.summary.eventStart
            ? new Date(this.summary.eventStart).toLocaleString('en-IN', { dateStyle: 'medium', timeStyle: 'short' })
            : '';
    }
    get canResend() {
        return !!this.summary.resendLabel;
    }
    get resendDisabled() {
        return this.busy || !this.resendTo;
    }
    get resendButtonLabel() {
        return 'Send: ' + this.summary.resendLabel;
    }
    get showGuestBox() {
        return this.summary.resendToGuests;
    }
    get hasPayments() {
        return this.summary.payments.length > 0;
    }
    get paymentRows() {
        return this.summary.payments.map((p) => ({
            ...p,
            amountText: money(p.amount),
            paidText: p.paidOn
                ? new Date(p.paidOn).toLocaleString('en-IN', { dateStyle: 'medium', timeStyle: 'short' })
                : '',
            refundButtonShown: p.canRefund && this.summary.mayRefund,
            refundNeedsPermission: p.canRefund && !this.summary.mayRefund,
            isRefunded: p.status === 'Refunded'
        }));
    }
    get refunding() {
        return !!this.refundPaymentId;
    }
    get refundDisabled() {
        return this.busy || !this.refundReason || this.refundReason.trim().length < 5;
    }
    get showCancelBox() {
        return this.summary.canCancelBooking;
    }

    // ---------- resend ----------
    handleResendTo(e) {
        this.resendTo = e.detail.value;
    }
    handleGuests(e) {
        this.alsoGuests = e.detail.checked;
    }
    async handleResend() {
        await this.run(async () => {
            const msg = await resendTicket({
                caseId: this.recordId,
                toAddress: this.resendTo,
                alsoGuests: this.alsoGuests
            });
            this.notice = msg;
            this.toast('Email sent', msg, 'success');
        });
    }

    // ---------- link a booking ----------
    handleLinkRef(e) {
        this.linkRef = e.detail.value;
    }
    async handleLink() {
        await this.run(async () => {
            const msg = await linkBooking({ caseId: this.recordId, reference: this.linkRef });
            this.notice = msg;
            this.linkRef = '';
            this.resendTo = '';
        });
    }

    // ---------- refund ----------
    handleStartRefund(e) {
        this.refundPaymentId = e.target.dataset.id;
        this.refundReason = '';
        this.error = undefined;
        this.notice = undefined;
    }
    handleReason(e) {
        this.refundReason = e.detail.value;
    }
    handleCancelBox(e) {
        this.cancelBooking = e.detail.checked;
    }
    handleAbortRefund() {
        this.refundPaymentId = undefined;
    }
    async handleRefund() {
        await this.run(async () => {
            const msg = await refund({
                caseId: this.recordId,
                paymentId: this.refundPaymentId,
                reason: this.refundReason,
                cancelBooking: this.cancelBooking
            });
            this.refundPaymentId = undefined;
            this.notice = msg;
            this.toast('Refund done', msg, 'success');
        });
    }

    // ---------- shared ----------
    async run(work) {
        this.error = undefined;
        this.notice = undefined;
        this.busy = true;
        try {
            await work();
            await this.load();
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
        } catch (e) {
            this.error = this.message(e);
        } finally {
            this.busy = false;
        }
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    message(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';
    }
}
