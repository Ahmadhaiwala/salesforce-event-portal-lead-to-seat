// Draws the Turnstile widget and posts the result to the page that embeds this frame
// (the turnstileCheck component). Messages: { from: 'turnstile-frame', type, token }
//   type 'token'   - the visitor passed; token is the one-time value Apex must confirm
//   type 'expired' - the token ran out of time (the widget gets a new one by itself)
//   type 'error'   - the widget could not run
(function () {
    var params = new URLSearchParams(window.location.search);
    var siteKey = params.get('k');

    // send only to the page that embedded us (falls back to any page if the browser hides the referrer)
    var target = '*';
    try {
        if (document.referrer) {
            target = new URL(document.referrer).origin;
        }
    } catch (e) { /* keep '*' */ }

    function send(type, token) {
        window.parent.postMessage({ from: 'turnstile-frame', type: type, token: token || '' }, target);
    }

    window.onTurnstileLoad = function () {
        if (!siteKey) {
            send('error');
            return;
        }
        window.turnstile.render('#w', {
            sitekey: siteKey,
            theme: 'light',
            callback: function (token) { send('token', token); },
            'expired-callback': function () { send('expired'); },
            'timeout-callback': function () { send('expired'); },
            'error-callback': function () { send('error'); }
        });
    };
})();
