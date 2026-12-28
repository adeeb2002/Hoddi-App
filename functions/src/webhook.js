'use strict';

const { safeEqual, verifySignature } = require('./security');
const { maskPhone } = require('./whatsappNotifier');

// Statuses can arrive out of order or twice; an order only ever moves forward.
const RANK = { sent: 1, delivered: 2, read: 3, failed: 4 };

// Returns what to merge into the notification state, or null when there is nothing new.
function statusPatch(state, { status, errors }) {
  if (!RANK[status] || RANK[status] <= (RANK[state.wa_status] ?? 0)) return null;
  if (status !== 'failed') return { wa_status: status };
  const code = errors?.[0]?.code ?? 'unknown';
  // Marked as failed so that the admin resend accepts it.
  return {
    wa_status: status,
    factory_notified: false,
    factory_notify_failed: true,
    factory_notify_last_error: `WhatsApp delivery failed: code ${code}`,
  };
}

// GET: Meta's subscription handshake.
function verifySubscription(query, verifyToken) {
  if (query['hub.mode'] !== 'subscribe' || !safeEqual(query['hub.verify_token'], verifyToken)) return null;
  return String(query['hub.challenge'] ?? '');
}

async function processUpdates(body, { applyStatus, alert, log }) {
  for (const entry of body?.entry ?? []) {
    for (const change of entry.changes ?? []) {
      for (const status of change.value?.statuses ?? []) {
        try {
          const patch = await applyStatus(status);
          if (patch?.wa_status === 'failed') {
            await alert(`${patch.factory_notify_last_error} (message ${status.id})`);
          }
        } catch (e) {
          log(`Status update failed for ${status.id}: ${e.message}`);
        }
      }
      for (const message of change.value?.messages ?? []) {
        // Logged only: no auto-reply.
        const text = String(message.text?.body ?? '').slice(0, 500);
        log(`Reply from ${maskPhone(message.from)} (${message.type}): ${text}`);
      }
    }
  }
}

async function handleWebhook(req, res, { appSecret, verifyToken, ...deps }) {
  if (req.method === 'GET') {
    const challenge = verifySubscription(req.query, verifyToken);
    return challenge === null
      ? res.status(403).send('Forbidden')
      : res.status(200).type('text/plain').send(challenge);
  }
  if (req.method !== 'POST') return res.status(405).send('Method not allowed');
  if (!verifySignature(req.rawBody, req.get('X-Hub-Signature-256'), appSecret)) {
    return res.status(401).send('Bad signature');
  }
  await processUpdates(req.body, deps);
  return res.status(200).send('ok');
}

module.exports = { statusPatch, verifySubscription, handleWebhook };
