// Remembering things in the browser. Storage can be blocked, so every call is safe to fail.

export const FORM_KEY = 'eventWizardForm'; // localStorage: the person's details, kept between visits
export const EVENTS_KEY = 'eventWizardEvents'; // sessionStorage: last event list, shown instantly while fresh data loads
export const EVENTS_MAX_AGE_MS = 10 * 60 * 1000;
export const PROGRESS_KEY = 'eventWizardStep'; // sessionStorage: where they are in this visit
export const VISIT_KEY = 'eventWizardVisit'; // sessionStorage: the pass earned by the first security check
export const VISIT_MAX_AGE_MS = 55 * 60 * 1000; // the server pass lasts 60 minutes
export const AUTH_KEY = 'eventWizardAuth'; // sessionStorage: the profile is verified for this visit (email and the code the server gave)
export const PET_KEY = 'eventWizardPet'; // sessionStorage: the pet name typed during sign up, only until the profile is created
export const PAY_KEY = 'eventWizardPay'; // sessionStorage: the event being paid for while the visitor is at Razorpay

// Storage can be blocked (private windows, strict settings), so every call is wrapped.
export function store(kind, key, value) {
    try {
        const s = kind === 'local' ? window.localStorage : window.sessionStorage;
        if (value === null) {
            s.removeItem(key);
        } else {
            s.setItem(key, JSON.stringify(value));
        }
    } catch (e) {
        // ignore: the wizard still works, it just won't remember
    }
}

export function readStore(kind, key) {
    try {
        const s = kind === 'local' ? window.localStorage : window.sessionStorage;
        const raw = s.getItem(key);
        return raw ? JSON.parse(raw) : null;
    } catch (e) {
        return null;
    }
}
