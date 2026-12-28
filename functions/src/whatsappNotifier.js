'use strict';

// Factory order notifications through Meta's WhatsApp Cloud API (approved Utility template).

const TIMEOUT_MS = 10000;
const DEFAULT_API_VERSION = 'v23.0';
const PERMANENT_CODES = [190, 132000, 132001, 132012, 132015, 131030, 368];
// Throttling and temporary Meta-side failures. 131042 is retried in case billing is fixed meanwhile.
const TRANSIENT_CODES = [4, 80007, 130429, 131000, 131016, 131042, 131056];

// Single source for the template: the create script submits this and buildParameters fills it.
const TEMPLATE = {
  body: 'طلبية جديدة رقم {{1}} من العميل {{2}}. التفاصيل: {{3}}. الإجمالي: {{4}} شيكل. يرجى التجهيز.',
  example: ['1024', 'أحمد', 'قميص×2 - بنطلون×1', '150'],
};

function normalizePhone(input) {
  const digits = String(input ?? '').replace(/\D/g, '').replace(/^00/, '');
  // International numbers never start with 0; a leading 0 means a local format.
  if (!/^[1-9]\d{8,14}$/.test(digits)) {
    throw new Error('FACTORY_PHONE is not an international number (e.g. +970...)');
  }
  return digits;
}

const maskPhone = (digits) => `${String(digits).slice(0, 4)}****${String(digits).slice(-4)}`;

const CUT_MARK = '… (تفاصيل ناقصة، راجعوا المحل)';

// Template parameters allow no newlines, tabs or long space runs, and must not be empty.
function cleanParam(value, max, cutMark = '…') {
  const text = String(value ?? '').replace(/\s+/g, ' ').trim();
  if (!text) return '-';
  return text.length > max ? `${text.slice(0, max - cutMark.length).trim()}${cutMark}` : text;
}

function describeItems(order, withLinks) {
  const items = (order.items ?? []).map((item) => {
    const variant = [item.product_color, item.size].filter(Boolean).join('، ');
    const extra = [];
    if (item.embroidery_description) extra.push(`التطريز: ${item.embroidery_description}`);
    if (withLinks && item.design_image_url) extra.push(`التصميم: ${item.design_image_url}`);
    return `${item.product_name}${variant ? ` (${variant})` : ''}×${item.quantity}`
      + (extra.length ? ` [${extra.join('، ')}]` : '');
  }).join(' - ');
  return [items, order.notes?.trim() && `ملاحظات: ${order.notes}`].filter(Boolean).join(' | ');
}

// `order` is the Firestore order document written by the app (firebase_sync_service.dart).
// The caps keep the whole rendered body under Meta's 1024 characters.
function buildParameters(order) {
  let details = describeItems(order, true);
  // Links are the first thing to drop: losing an item would be worse.
  if (details.length > 750) details = describeItems(order, false);
  return [
    cleanParam(String(order.sync_id ?? '').slice(0, 8), 20),
    cleanParam(order.customer_name, 80),
    cleanParam(details, 750, CUT_MARK),
    cleanParam(order.total_price, 20),
  ];
}

const dryRun = (env) => env.WHATSAPP_DRY_RUN?.trim().toLowerCase() === 'true';

function loadConfig(env = process.env) {
  const required = dryRun(env) ? ['FACTORY_PHONE'] : ['WA_TOKEN', 'WA_PHONE_NUMBER_ID', 'FACTORY_PHONE'];
  const missing = required.filter((name) => !env[name]?.trim());
  if (missing.length) throw new Error(`Missing configuration: ${missing.join(', ')}`);
  return {
    dryRun: dryRun(env),
    token: env.WA_TOKEN?.trim(),
    phoneNumberId: env.WA_PHONE_NUMBER_ID?.trim(),
    version: env.WA_API_VERSION?.trim() || DEFAULT_API_VERSION,
    phone: normalizePhone(env.FACTORY_PHONE),
    templateName: env.WA_TEMPLATE_NAME?.trim() || 'new_order_factory',
    templateLang: env.WA_TEMPLATE_LANG?.trim() || 'ar',
  };
}

// A provider sends the four template parameters and returns the provider's message id.
// Errors thrown here are stored and logged, so they never carry the token, phone or response text.
const providers = {
  async meta(config, parameters, fetchImpl) {
    let response;
    try {
      response = await fetchImpl(
        `https://graph.facebook.com/${config.version}/${config.phoneNumberId}/messages`,
        {
          method: 'POST',
          headers: { Authorization: `Bearer ${config.token}`, 'Content-Type': 'application/json' },
          body: JSON.stringify({
            messaging_product: 'whatsapp',
            to: config.phone,
            type: 'template',
            template: {
              name: config.templateName,
              language: { code: config.templateLang },
              components: [{ type: 'body', parameters: parameters.map((text) => ({ type: 'text', text })) }],
            },
          }),
          signal: AbortSignal.timeout(TIMEOUT_MS),
        },
      );
    } catch (e) {
      throw new Error(`WhatsApp unreachable: ${e.name === 'TimeoutError' ? 'timeout' : e.cause?.code || e.name}`);
    }

    const body = await response.json().catch(() => ({}));
    if (!response.ok) {
      const code = body.error?.code;
      const error = new Error(`WhatsApp HTTP ${response.status}${code !== undefined ? ` code ${code}` : ''}`);
      const transient = TRANSIENT_CODES.includes(code) || response.status === 429
        || response.status >= 500 || body.error?.is_transient === true;
      error.permanent = PERMANENT_CODES.includes(code) || !transient;
      throw error;
    }
    // Success means "accepted", not "delivered": delivery arrives on the webhook.
    return body.messages?.[0]?.id ?? null;
  },
};

async function sendOrderToFactory(order, { env = process.env, fetchImpl = fetch, log = console.log } = {}) {
  let config;
  try {
    config = loadConfig(env);
  } catch (error) {
    throw Object.assign(error, { permanent: true });
  }
  const parameters = buildParameters(order);
  const maskedPhone = maskPhone(config.phone);
  if (config.dryRun) {
    log(`[dry run] ${config.templateName} to ${maskedPhone}: ${JSON.stringify(parameters)}`);
    return { dryRun: true, messageId: null, maskedPhone };
  }
  const messageId = await providers.meta(config, parameters, fetchImpl);
  return { dryRun: false, messageId, maskedPhone };
}

module.exports = {
  DEFAULT_API_VERSION, TEMPLATE, normalizePhone, maskPhone, cleanParam,
  buildParameters, loadConfig, sendOrderToFactory,
};
