// Small text helpers shared by the wizard and its child components.

// What an email box keeps while someone types or pastes: characters an email can never contain are dropped, and
// only the first @ stays.
export function cleanEmailText(raw) {
    let clean = String(raw || '').replace(/[^A-Za-z0-9._%+@-]/g, '');
    const at = clean.indexOf('@');
    if (at !== -1) clean = clean.slice(0, at + 1) + clean.slice(at + 1).replace(/@/g, '');
    return clean;
}
