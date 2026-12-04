import { LightningElement, api } from 'lwc';
import FRAME from '@salesforce/resourceUrl/TurnstileFrame';

// The Cloudflare Turnstile security check. The widget runs inside a small page (the TurnstileFrame
// static resource) shown in an iframe, because Cloudflare's script cannot run inside a Lightning
// Web Component on an Experience site. The page posts the result back here.
//
// Events: tokenchange, detail { token }. The token is '' while there is none (not passed yet, expired,
// error, or just reset). Call reset() after every submit: a token works only once.
export default class TurnstileCheck extends LightningElement {
    @api siteKey;
    run = 0;

    connectedCallback() {
        this.onMessage = (event) => this.handleMessage(event);
        window.addEventListener('message', this.onMessage);
    }

    disconnectedCallback() {
        window.removeEventListener('message', this.onMessage);
    }

    // a new "run" value reloads the frame, which gives the visitor a fresh check
    get src() {
        return FRAME + '/index.html?k=' + encodeURIComponent(this.siteKey || '') + '&r=' + this.run;
    }

    @api
    reset() {
        this.run += 1;
        this.emit('');
    }

    handleMessage(event) {
        // only messages from our own frame
        let expected;
        try {
            expected = new URL(this.src, window.location.href).origin;
        } catch (e) {
            return;
        }
        if (event.origin !== expected) return;
        const data = event.data;
        if (!data || data.from !== 'turnstile-frame') return;
        this.emit(data.type === 'token' ? data.token || '' : '');
    }

    emit(token) {
        this.dispatchEvent(new CustomEvent('tokenchange', { detail: { token } }));
    }
}
