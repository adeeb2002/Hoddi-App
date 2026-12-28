'use strict';

// Retry and idempotency rules. Storage and transport are injected so tests never touch either.

const MAX_ATTEMPTS = 5;
const CONFIRMED_STATUS = 'in_embroidery';

// The app has no "confirmed" status: an order goes to the factory when it enters embroidery.
function becameConfirmed(before, after) {
  return Boolean(after) && !after.is_deleted &&
    after.status === CONFIRMED_STATUS && before?.status !== CONFIRMED_STATUS;
}

// Must run one at a time (the task queue has concurrency 1): that is what prevents double sends.
// Throwing asks Cloud Tasks to retry with exponential backoff.
async function deliver({ getState, saveState, getOrder, send, reschedule, alert, now = () => new Date() }) {
  const state = (await getState()) ?? {};
  if (state.factory_notified) return 'already-sent';
  if (state.factory_notify_failed) return 'already-failed';

  const order = await getOrder();
  if (!order || order.is_deleted || order.status === 'cancelled') return 'skipped';

  const attempts = (state.factory_notify_attempts ?? 0) + 1;
  let result;
  try {
    result = await send(order);
  } catch (error) {
    const failed = attempts >= MAX_ATTEMPTS;
    await saveState({
      factory_notified: false,
      factory_notify_failed: failed,
      factory_notify_attempts: attempts,
      factory_notify_last_error: error.message,
    });
    if (failed) {
      await alert(`Factory WhatsApp failed for order ${order.sync_id}: ${error.message}`);
      return 'failed';
    }
    if (error.retryAfterSeconds) {
      await reschedule(error.retryAfterSeconds);
      return 'rescheduled';
    }
    throw error;
  }

  await saveState({
    factory_notified: true,
    factory_notify_failed: false,
    factory_notified_at: now().toISOString(),
    factory_notify_attempts: attempts,
    factory_notify_last_error: null,
    openwa_message_id: result.messageId,
  });
  return 'sent';
}

module.exports = { MAX_ATTEMPTS, becameConfirmed, deliver };
