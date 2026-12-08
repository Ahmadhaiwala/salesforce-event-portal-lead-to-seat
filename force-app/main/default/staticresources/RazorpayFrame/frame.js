// Opens the Razorpay payment window on top of the registration page and tells the page how it went.
// The page (the razorpayCheckout component) shows this file in a full-size iframe, then sends the order to pay.
// Messages we send up:  { from: 'razorpay-frame', type, ... }
//   type 'ready'    - this page is loaded and can take an order
//   type 'success'  - the visitor paid; paymentId and orderId are Razorpay's (the server still asks Razorpay itself)
//   type 'failed'   - one attempt failed (the window stays open so they can try another way); reason is the text
//   type 'dismiss'  - the visitor closed the window without paying
//   type 'error'    - the window could not open
// Message we take:      { to: 'razorpay-frame', type: 'open', options: { key, orderId, amountPaise, description, name, email } }
(function () {
    // send only to the page that embedded us (falls back to any page if the browser hides the referrer)
    var target = '*';
    try {
        if (document.referrer) {
            target = new URL(document.referrer).origin;
        }
    } catch (e) { /* keep '*' */ }

    function send(type, extra) {
        var msg = { from: 'razorpay-frame', type: type };
        for (var k in (extra || {})) { msg[k] = extra[k]; }
        window.parent.postMessage(msg, target);
    }

    window.addEventListener('message', function (event) {
        // only the page that embeds us may start a payment
        if (event.source !== window.parent) return;
        var data = event.data;
        if (!data || data.to !== 'razorpay-frame' || data.type !== 'open' || !data.options) return;
        openWindow(data.options);
    });

    function openWindow(o) {
        if (!window.Razorpay) {
            send('error', { reason: 'The payment window could not be loaded.' });
            return;
        }
        try {
            var rzp = new window.Razorpay({
                key: o.key,
                order_id: o.orderId,
                amount: o.amountPaise,
                currency: 'INR',
                name: 'Event registration',
                description: o.description || '',
                prefill: { name: o.name || '', email: o.email || '' },
                theme: { color: '#0B0B0B' },
                handler: function (res) {
                    send('success', { paymentId: res.razorpay_payment_id, orderId: res.razorpay_order_id });
                },
                modal: {
                    ondismiss: function () { send('dismiss'); }
                }
            });
            rzp.on('payment.failed', function (res) {
                send('failed', { reason: res && res.error ? res.error.description || '' : '' });
            });
            rzp.open();
        } catch (e) {
            send('error', { reason: 'The payment window could not be opened.' });
        }
    }

    send('ready');
})();
