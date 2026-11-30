import { LightningElement, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getOpenEvents from '@salesforce/apex/EventController.getOpenEvents';
import registerCandidate from '@salesforce/apex/EventController.registerCandidate';

const EMPTY_FORM = {
    firstName: '',
    lastName: '',
    email: '',
    phone: '',
    jobTitle: '',
    qualification: '',
    company: '',
    yearsExperience: '',
    eventId: ''
};

export default class RegistrationWizard extends LightningElement {
    step = 1;                       // which screen is showing (1, 2 or 3)
    form = { ...EMPTY_FORM };       // everything the user has typed
    events = [];                    // open events from Apex
    isSaving = false;
    done = false;                   // true after a successful submit
    resultMessage = '';
    resultIcon = 'utility:success';

    wiredEventsResult;

    // @wire = Apex is called automatically and the UI re-renders when data arrives
    @wire(getOpenEvents)
    wiredEvents(result) {
        this.wiredEventsResult = result;
        if (result.data) {
            this.events = result.data;
        } else if (result.error) {
            this.events = [];
            this.toast('Could not load events', this.errorText(result.error), 'error');
        }
    }

    // ---------- computed values used by the HTML ----------
    get currentStep() { return String(this.step); }
    get isStep1() { return this.step === 1; }
    get isStep2() { return this.step === 2; }
    get isStep3() { return this.step === 3; }
    get showBack() { return this.step > 1; }
    get showNext() { return this.step < 3; }
    get hasEvents() { return this.events.length > 0; }

    get eventCards() {
        return this.events.map((ev) => {
            const seats = ev.Remaining_Seats__c;
            const isFull = !(seats > 0);
            const special = ev.Allow_Special_Requests__c === true;
            const selected = ev.Id === this.form.eventId;
            // Full events are greyed out and disabled unless special requests are allowed
            const disabled = isFull && !special;

            let badge = seats + ' seats left';
            let badgeClass = 'badge badge-ok';
            if (isFull && special) {
                badge = 'Full - request a spot';
                badgeClass = 'badge badge-special';
            } else if (isFull) {
                badge = 'Full';
                badgeClass = 'badge badge-full';
            }

            return {
                id: ev.Id,
                name: ev.Name,
                dateLabel: ev.Start_DateTime__c ? new Date(ev.Start_DateTime__c).toLocaleString() : '',
                badge,
                badgeClass,
                disabled,
                cardClass: 'event-card' + (selected ? ' selected' : '') + (disabled ? ' disabled' : '')
            };
        });
    }

    // ---------- handlers ----------
    handleChange(event) {
        this.form = { ...this.form, [event.target.name]: event.target.value };
    }

    handleSelectEvent(event) {
        this.form = { ...this.form, eventId: event.currentTarget.dataset.id };
    }

    handleNext() {
        if (this.screenIsValid()) {
            this.step += 1;
        }
    }

    handleBack() {
        this.step -= 1;
    }

    handleRestart() {
        this.form = { ...EMPTY_FORM };
        this.step = 1;
        this.done = false;
    }

    async handleSubmit() {
        if (!this.form.eventId) {
            this.toast('Pick an event', 'Please choose an event to continue.', 'warning');
            return;
        }
        this.isSaving = true;
        try {
            const result = await registerCandidate({ data: this.form });
            await refreshApex(this.wiredEventsResult);   // seat counts changed

            if (result.outcome === 'FULL') {
                // Loop back to screen 3 so the person can choose another event
                this.toast('Event full', result.message, 'warning');
                this.form = { ...this.form, eventId: '' };
                this.step = 3;
            } else {
                this.resultMessage = result.message;
                this.resultIcon = result.outcome === 'BOOKED' ? 'utility:success' : 'utility:clock';
                this.toast(result.outcome === 'BOOKED' ? "You're booked!" : 'Request received',
                           result.message, result.outcome === 'BOOKED' ? 'success' : 'info');
                this.done = true;
            }
        } catch (error) {
            this.toast('Registration failed', this.errorText(error), 'error');
        } finally {
            this.isSaving = false;
        }
    }

    // ---------- helpers ----------
    // Check the required lightning-inputs on the current screen
    screenIsValid() {
        const inputs = [...this.template.querySelectorAll('lightning-input')];
        return inputs.reduce((allValid, input) => {
            input.reportValidity();
            return allValid && input.checkValidity();
        }, true);
    }

    errorText(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        return (error && error.message) || 'Unknown error';
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
