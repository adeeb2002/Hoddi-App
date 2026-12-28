'use strict';

// Plain-text order notifications through a self-hosted OpenWA gateway.

const TIMEOUT_MS = 10000;
const MAX_TEXT = 4096; // OpenWA send-text limit

function normalizePhone(input) {
  const digits = String(input ?? '').replace(/\D/g, '').replace(/^00/, '');
  // International numbers never start with 0; a leading 0 means a local format.
  if (!/^[1-9]\d{8,14}$/.test(digits)) {
    throw new Error('FACTORY_PHONE is not an international number (e.g. +970...)');
  }
  return digits;
}

const maskPhone = (digits) => `${digits.slice(0, 4)}****${digits.slice(-4)}`;

function loadConfig(env = process.env) {
  const required = ['OPENWA_URL', 'OPENWA_API_KEY', 'OPENWA_SESSION_ID', 'FACTORY_PHONE'];
  const missing = required.filter((name) => !env[name]?.trim());
  if (missing.length) throw new Error(`Missing configuration: ${missing.join(', ')}`);

  const url = env.OPENWA_URL.trim().replace(/\/+$/, '');
  if (!/^(https:\/\/|http:\/\/(localhost|127\.0\.0\.1)(:|\/|$))/.test(url)) {
    throw new Error('OPENWA_URL must use https (the API key travels with every request)');
  }
  return {
    url,
    apiKey: env.OPENWA_API_KEY.trim(),
    sessionId: env.OPENWA_SESSION_ID.trim(),
    phone: normalizePhone(env.FACTORY_PHONE),
    currency: env.CURRENCY?.trim() || '₪',
  };
}

// `order` is the Firestore order document written by the app (firebase_sync_service.dart).
function buildMessage(order, currency) {
  const lines = [`طلبية جديدة رقم ${String(order.sync_id).slice(0, 8)}`];
  if (order.customer_name) lines.push(`العميل: ${order.customer_name}`);
  if (order.items?.length) {
    lines.push('الأصناف:');
    for (const item of order.items) {
      const variant = [item.product_color, item.size].filter(Boolean).join('، ');
      lines.push(`- ${item.product_name}${variant ? ` (${variant})` : ''} × ${item.quantity}`);
      if (item.embroidery_description) lines.push(`  التطريز: ${item.embroidery_description}`);
      if (item.design_image_url) lines.push(`  التصميم: ${item.design_image_url}`);
    }
  }
  if (typeof order.total_price === 'number') lines.push(`الإجمالي: ${order.total_price} ${currency}`);
  if (order.notes) lines.push(`ملاحظات: ${order.notes}`);
  return lines.join('\n').slice(0, MAX_TEXT);
}

// Errors thrown here are stored and logged, so they never carry the key, phone or response text.
async function sendOrderToFactory(order, { env = process.env, fetchImpl = fetch } = {}) {
  const config = loadConfig(env);
  let response;
  try {
    response = await fetchImpl(
      `${config.url}/api/sessions/${encodeURIComponent(config.sessionId)}/messages/send-text`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'X-API-Key': config.apiKey },
        body: JSON.stringify({
          chatId: `${config.phone}@c.us`,
          text: buildMessage(order, config.currency),
        }),
        signal: AbortSignal.timeout(TIMEOUT_MS),
      },
    );
  } catch (e) {
    throw new Error(`OpenWA unreachable: ${e.name === 'TimeoutError' ? 'timeout' : e.cause?.code || e.name}`);
  }

  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    const error = new Error(`OpenWA HTTP ${response.status}${body.code ? ` ${body.code}` : ''}`);
    if (response.status === 429) error.retryAfterSeconds = body.retryAfterSeconds;
    throw error;
  }
  // 201 means "accepted by the gateway", not "delivered".
  return { messageId: body.messageId ?? null, maskedPhone: maskPhone(config.phone) };
}

module.exports = { normalizePhone, maskPhone, loadConfig, buildMessage, sendOrderToFactory };
