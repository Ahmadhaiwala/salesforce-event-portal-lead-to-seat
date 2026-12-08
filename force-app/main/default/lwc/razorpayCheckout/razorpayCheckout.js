import { LightningElement, api } from 'lwc';
import FRAME from '@salesforce/resourceUrl/RazorpayFrame';

// The Razorpay payment window, opened on this page instead of sending the visitor away to Razorpay.
// Razorpay's script runs inside a small page (the RazorpayFrame static resource) shown in an iframe, for the same
// reason as the security check: its script cannot run inside a Lightning Web Component on an Experience site.
//
// Call open({ key, orderId, amountPaise, description, name, email }). Events:
//   paid     detail { paymentId, orderId }   the visitor paid (the server still asks Razorpay before booking)
//   failed   detail { reason }               one attempt failed; the window stays open for another try
//   closed   detail { reason }               the window is gone without a payment (closed by the visitor, or an error)
export default class RazorpayCheckout extends LightningElement {
    isOpen = false;
    options = null;
    run = 0;

    connectedCallback() {
        this.onMessage = (event) => this.handleMessage(event);
        window.addEventListener('message', this.onMessage);
    }

    disconnectedCallback() {
        window.removeEventListener('message', this.onMessage);
    }

    get src() {
        return FRAME + '/index.html?r=' + this.run;
    }

    @api
    open(options) {
        this.options = options;
        this.run += 1;
        this.isOpen = true;
    }

    handleMessage(event) {
        if (!this.isOpen) return;
        // only messages from our own frame
        let expected;
        try {
            expected = new URL(this.src, window.location.href).origin;
        } catch (e) {
            return;
        }
        if (event.origin !== expected) return;
        const data = event.data;
        if (!data || data.from !== 'razorpay-frame') return;

        if (data.type === 'ready') {
            const frame = this.template.querySelector('iframe');
            if (frame && frame.contentWindow && this.options) {
                frame.contentWindow.postMessage({ to: 'razorpay-frame', type: 'open', options: this.options }, expected);
            }
        } else if (data.type === 'success') {
            this.close();
            this.dispatchEvent(new CustomEvent('paid', { detail: { paymentId: data.paymentId, orderId: data.orderId } }));
        } else if (data.type === 'failed') {
            this.dispatchEvent(new CustomEvent('failed', { detail: { reason: data.reason || '' } }));
        } else if (data.type === 'dismiss' || data.type === 'error') {
            this.close();
            this.dispatchEvent(new CustomEvent('closed', { detail: { reason: data.type === 'error' ? data.reason || '' : '' } }));
        }
    }

    close() {
        this.isOpen = false;
        this.options = null;
    }
}
