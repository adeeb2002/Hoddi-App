'use strict';

const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getFunctions } = require('firebase-admin/functions');
const { setGlobalOptions } = require('firebase-functions/v2');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { onTaskDispatched } = require('firebase-functions/v2/tasks');
const { onRequest } = require('firebase-functions/v2/https');
const { defineSecret, defineString } = require('firebase-functions/params');

const { sendOrderToFactory } = require('./src/whatsappNotifier');
const { MAX_ATTEMPTS, becameConfirmed, deliver } = require('./src/delivery');
const { safeEqual, verifySignature } = require('./src/security');
const { alert } = require('./src/alert');

const apiKey = defineSecret('OPENWA_API_KEY');
const adminKey = defineSecret('ADMIN_API_KEY');
const webhookSecret = defineSecret('OPENWA_WEBHOOK_SECRET');
const region = defineString('NOTIFY_REGION', { default: 'europe-west1' });

initializeApp();
setGlobalOptions({ region, maxInstances: 1 });

const SEND_GAP_MS = 3000;
// Anyone signed in can write under any shop id, so only the configured shop may send.
const shopId = () => process.env.FACTORY_SHOP_ID || 'hoodie_shop_main';
const shopRef = () => getFirestore().collection('shops').doc(shopId());
// Kept outside the order document: firestore.rules rejects unknown order fields,
// so adding them there would break every later sync of that order. Clients cannot read this.
const stateRef = (orderId) => shopRef().collection('factory_notifications').doc(orderId);

function enqueue(orderId, scheduleDelaySeconds = 0) {
  const location = process.env.NOTIFY_REGION || 'europe-west1';
  return getFunctions()
    .taskQueue(`locations/${location}/functions/sendFactoryOrder`)
    .enqueue({ orderId }, { scheduleDelaySeconds });
}

exports.onOrderConfirmed = onDocumentWritten(
  { document: 'shops/{shopId}/orders/{orderId}', retry: true },
  async (event) => {
    if (event.params.shopId !== shopId()) return;
    // retry: true covers a failed enqueue; give up on events older than an hour.
    if (Date.now() - Date.parse(event.time) > 3600000) return;
    if (!becameConfirmed(event.data.before.data(), event.data.after.data())) return;
    await enqueue(event.params.orderId);
  },
);

exports.sendFactoryOrder = onTaskDispatched(
  {
    secrets: [apiKey],
    concurrency: 1,
    retryConfig: { maxAttempts: MAX_ATTEMPTS, minBackoffSeconds: 30, maxBackoffSeconds: 600 },
    rateLimits: { maxConcurrentDispatches: 1 },
  },
  async (request) => {
    const { orderId } = request.data;
    const outcome = await deliver({
      getState: async () => (await stateRef(orderId).get()).data(),
      saveState: (patch) => stateRef(orderId).set(patch, { merge: true }),
      getOrder: async () => (await shopRef().collection('orders').doc(orderId).get()).data(),
      send: async (order) => {
        const result = await sendOrderToFactory(order);
        console.log(`Order ${orderId} accepted by OpenWA for ${result.maskedPhone}`);
        return result;
      },
      reschedule: (seconds) => enqueue(orderId, seconds),
      alert,
    });
    console.log(`Order ${orderId}: ${outcome}`);
    // Never burst: the queue runs one task at a time, so this spaces the messages.
    if (outcome === 'sent') await new Promise((done) => setTimeout(done, SEND_GAP_MS));
  },
);

exports.resendFactoryOrder = onRequest({ secrets: [adminKey] }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).send('POST only');
  if (!safeEqual(req.get('X-Admin-Key'), adminKey.value())) return res.status(401).send('Unauthorized');
  const orderId = req.body?.orderId;
  if (typeof orderId !== 'string' || !/^[\w-]{1,128}$/.test(orderId)) {
    return res.status(400).send('orderId is required');
  }
  const state = (await stateRef(orderId).get()).data();
  if (!state?.factory_notify_failed) return res.status(409).send('This order has no failed notification');
  await stateRef(orderId).set({ factory_notify_failed: false, factory_notify_attempts: 0 }, { merge: true });
  await enqueue(orderId);
  return res.status(202).send('Queued');
});

exports.openwaWebhook = onRequest({ secrets: [webhookSecret] }, async (req, res) => {
  if (!verifySignature(req.rawBody, req.get('X-OpenWA-Signature'), webhookSecret.value())) {
    return res.status(401).send('Bad signature');
  }
  const { event, data } = req.body;
  if (event === 'session.status' && ['disconnected', 'failed', 'action_required'].includes(data?.status)) {
    await alert(`OpenWA WhatsApp session is ${data.status}: factory messages will not be sent`);
  }
  return res.status(200).send('ok');
});
