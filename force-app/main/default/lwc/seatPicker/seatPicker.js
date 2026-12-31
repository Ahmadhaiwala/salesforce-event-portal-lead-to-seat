// The "how many seats" screen: seat buttons, the table of chairs, one form per extra attendee and the price.
// It only draws what the wizard gives it and reports what the visitor does; all booking logic stays in the wizard.
//   out: back, changeevent, seatsubmit, seatpick { seats }, guestopen { index }, guestprev, guestnext,
//        guestvalue { index, field, value, touched }, guestenter { index, field, value }
import { LightningElement, api } from 'lwc';
import EVENT_ART from '@salesforce/resourceUrl/EventArt';
import { cleanEmailText } from 'c/formUtils';

const ART = {
    seatsMorning: `${EVENT_ART}/seats-morning.svg`,
    seatsAfternoon: `${EVENT_ART}/seats-afternoon.svg`,
    seatsEvening: `${EVENT_ART}/seats-evening.svg`,
    seatsNight: `${EVENT_ART}/seats-night.svg`
};

export default class SeatPicker extends LightningElement {
    @api currentGuest;
    @api eventBar;
    @api freeLineText;
    @api guestChairs;
    @api guestDots;
    @api hasGuests;
    @api hasPriceLine;
    @api nextDisabled;
    @api pagerSub;
    @api pagerTitle;
    @api prevDisabled;
    @api priceLineText;
    @api priceSummary;
    @api qtyHint;
    @api seatActionLabel;
    @api seatPicks;
    @api seatQty;
    @api seatStepTitle;
    @api seatWord;
    @api seatsSubline;
    @api seatsText;
    @api soloNote;
    @api submitDisabled;

    art = ART;

    // the wizard calls this after moving to another attendee
    @api
    focusAttendee() {
        const el = this.template.querySelector('.s3form input');
        if (el) el.focus();
    }

    send(name, detail) {
        this.dispatchEvent(new CustomEvent(name, { detail }));
    }

    // the attendee box an event came from: which person, which field, and what it now says
    readBox(input) {
        const { i, f } = input.dataset;
        const value = f === 'email' ? cleanEmailText(input.value) : input.value || '';
        return { index: Number(i), field: f, value };
    }

    handleBack() {
        this.send('back');
    }

    handleChangeEvent() {
        this.send('changeevent');
    }

    handleSubmit() {
        this.send('seatsubmit');
    }

    handleSeatPick(event) {
        this.send('seatpick', { seats: Number(event.currentTarget.dataset.k) });
    }

    handleGuestDot(event) {
        this.send('guestopen', { index: Number(event.currentTarget.dataset.i) });
    }

    handleGuestPrev() {
        this.send('guestprev');
    }

    handleGuestNext() {
        this.send('guestnext');
    }

    // while typing an email: drop characters an email cannot contain, straight in the box
    handleGuestInput(event) {
        const box = this.readBox(event.target);
        if (box.value !== event.target.value) event.target.value = box.value;
        this.send('guestvalue', { ...box, touched: false });
    }

    handleGuestChange(event) {
        this.send('guestvalue', { ...this.readBox(event.target), touched: true });
    }

    handleGuestKey(event) {
        if (event.key !== 'Enter' || !event.target.dataset || event.target.dataset.i === undefined) return;
        event.preventDefault();
        this.send('guestenter', this.readBox(event.target));
    }
}
