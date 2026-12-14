import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getTemplates from '@salesforce/apex/SupportReplyController.getTemplates';
import getDraft from '@salesforce/apex/SupportReplyController.getDraft';
import sendReply from '@salesforce/apex/SupportReplyController.sendReply';

export default class SupportReply extends LightningElement {
    @api recordId;

    templateOptions = [];
    templateName;
    toAddress = '';
    subject = '';
    body = '';
    loading = false;
    sending = false;
    error;
    sentNote;

    @wire(getTemplates)
    wiredTemplates({ data, error }) {
        if (data) {
            this.templateOptions = data.map((t) => ({ label: t.label, value: t.value }));
        } else if (error) {
            this.error = this.message(error);
        }
    }

    get hasDraft() {
        return !!this.templateName;
    }

    get sendDisabled() {
        return this.sending || this.loading || !this.toAddress || !this.subject || !this.body;
    }

    async handleTemplate(event) {
        this.templateName = event.detail.value;
        this.error = undefined;
        this.sentNote = undefined;
        this.loading = true;
        try {
            const draft = await getDraft({ caseId: this.recordId, templateName: this.templateName });
            this.toAddress = draft.toAddress || '';
            this.subject = draft.subject || '';
            this.body = draft.body || '';
        } catch (e) {
            this.error = this.message(e);
        } finally {
            this.loading = false;
        }
    }

    handleTo(event) {
        this.toAddress = event.detail.value;
    }
    handleSubject(event) {
        this.subject = event.detail.value;
    }
    handleBody(event) {
        this.body = event.detail.value;
    }

    handleClear() {
        this.templateName = undefined;
        this.toAddress = '';
        this.subject = '';
        this.body = '';
        this.error = undefined;
    }

    async handleSend() {
        this.error = undefined;
        this.sending = true;
        try {
            await sendReply({
                caseId: this.recordId,
                toAddress: this.toAddress,
                subject: this.subject,
                body: this.body
            });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Reply sent',
                    message: 'The email was sent and logged on this case.',
                    variant: 'success'
                })
            );
            const sentTo = this.toAddress;
            this.handleClear();
            this.sentNote = 'Sent to ' + sentTo + '. It is logged in the activity timeline.';
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
        } catch (e) {
            this.error = this.message(e);
        } finally {
            this.sending = false;
        }
    }

    message(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';
    }
}
