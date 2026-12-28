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
const { safeEqual } = require('./src/security');
const { handleWebhook, statusPatch } = require('./src/webhook');
const { alert } = require('./src/alert');

const waToken = defineSecret('WA_TOKEN');
const waAppSecret = defineSecret('WA_APP_SECRET');
const waVerifyToken = defineSecret('WA_VERIFY_TOKEN');
const adminKey = defineSecret('ADMIN_API_KEY');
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

function enqueue(orderId) {
  const location = process.env.NOTIFY_REGION || 'europe-west1';
  return getFunctions()
    .taskQueue(`locations/${location}/functions/sendFactoryOrder`)
    .enqueue({ orderId });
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
    secrets: [waToken],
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
        if (!result.dryRun) console.log(`Order ${orderId} accepted by WhatsApp for ${result.maskedPhone}`);
        return result;
      },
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

async function applyStatus(status) {
  const found = await shopRef().collection('factory_notifications')
    .where('wa_message_id', '==', status.id).limit(1).get();
  if (found.empty) {
    console.log(`Status ${status.status} for a message with no order: ${status.id}`);
    return null;
  }
  const { ref } = found.docs[0];
  return getFirestore().runTransaction(async (tx) => {
    const patch = statusPatch((await tx.get(ref)).data() ?? {}, status);
    if (patch) tx.set(ref, patch, { merge: true });
    return patch;
  });
}

exports.whatsappWebhook = onRequest({ secrets: [waAppSecret, waVerifyToken] }, (req, res) =>
  handleWebhook(req, res, {
    appSecret: waAppSecret.value(),
    verifyToken: waVerifyToken.value(),
    applyStatus,
    alert,
    log: console.log,
  }));
