'use strict';

const test = require('node:test');
const assert = require('node:assert');
const crypto = require('node:crypto');

const { normalizePhone, maskPhone, loadConfig, buildMessage, sendOrderToFactory } = require('../src/whatsappNotifier');
const { becameConfirmed, deliver } = require('../src/delivery');
const { verifySignature } = require('../src/security');
const { alert } = require('../src/alert');

const env = {
  OPENWA_URL: 'https://wa.example.test/',
  OPENWA_API_KEY: 'test-key',
  OPENWA_SESSION_ID: 'session-1',
  FACTORY_PHONE: '+970 590-000-000',
};
const order = {
  sync_id: 'abcdef12-3456',
  status: 'in_embroidery',
  customer_name: 'سارة',
  total_price: 120,
  notes: '',
  items: [{ product_name: 'هودي', product_color: 'أسود', size: 'L', quantity: 2 }],
};
const reply = (status, body) => async () => ({ ok: status < 300, status, json: async () => body });

test('phone normalization', () => {
  assert.strictEqual(normalizePhone('+970 590-000-000'), '970590000000');
  assert.strictEqual(normalizePhone('00970590000000'), '970590000000');
  for (const bad of ['0590000000', '123', '', undefined]) assert.throws(() => normalizePhone(bad));
  assert.strictEqual(maskPhone('970590000000'), '9705****0000');
});

test('config fails fast and refuses plain http', () => {
  assert.throws(() => loadConfig({}), /OPENWA_URL, OPENWA_API_KEY, OPENWA_SESSION_ID, FACTORY_PHONE/);
  assert.throws(() => loadConfig({ ...env, OPENWA_URL: 'http://wa.example.test' }), /https/);
  assert.throws(() => loadConfig({ ...env, OPENWA_URL: 'http://localhost.evil.test' }), /https/);
  assert.strictEqual(loadConfig({ ...env, OPENWA_URL: 'http://localhost:2785' }).url, 'http://localhost:2785');
});

test('message holds only the fields the order has', () => {
  assert.strictEqual(
    buildMessage(order, '₪'),
    'طلبية جديدة رقم abcdef12\nالعميل: سارة\nالأصناف:\n- هودي (أسود، L) × 2\nالإجمالي: 120 ₪',
  );
  assert.match(buildMessage({ ...order, notes: 'مستعجل' }, '₪'), /ملاحظات: مستعجل/);
});

test('send posts to OpenWA and reports errors without secrets', async () => {
  let call;
  const result = await sendOrderToFactory(order, {
    env,
    fetchImpl: async (url, options) => {
      call = { url, options };
      return { ok: true, status: 201, json: async () => ({ messageId: 'm1' }) };
    },
  });
  assert.strictEqual(call.url, 'https://wa.example.test/api/sessions/session-1/messages/send-text');
  assert.strictEqual(call.options.headers['X-API-Key'], 'test-key');
  assert.strictEqual(JSON.parse(call.options.body).chatId, '970590000000@c.us');
  assert.strictEqual(result.messageId, 'm1');

  const limited = reply(429, { code: 'SEND_PACING_LIMITED', retryAfterSeconds: 60, message: 'test-key' });
  await assert.rejects(sendOrderToFactory(order, { env, fetchImpl: limited }), (e) => {
    assert.strictEqual(e.message, 'OpenWA HTTP 429 SEND_PACING_LIMITED');
    return e.retryAfterSeconds === 60;
  });
});

test('confirmation is the transition into embroidery', () => {
  const confirmed = { status: 'in_embroidery' };
  assert.ok(becameConfirmed({ status: 'new' }, confirmed));
  assert.ok(becameConfirmed(undefined, confirmed)); // first sync of an offline order
  assert.ok(!becameConfirmed(confirmed, confirmed));
  assert.ok(!becameConfirmed({ status: 'new' }, { ...confirmed, is_deleted: true }));
  assert.ok(!becameConfirmed(confirmed, undefined));
});

function harness(send, current = order) {
  const h = { state: undefined, sends: 0, delays: [], alerts: [] };
  h.run = () => deliver({
    getState: async () => h.state,
    saveState: async (patch) => { h.state = { ...h.state, ...patch }; },
    getOrder: async () => current,
    send: async (o) => { h.sends += 1; return send(o); },
    reschedule: async (seconds) => h.delays.push(seconds),
    alert: async (text) => h.alerts.push(text),
  });
  return h;
}

test('an order is sent once', async () => {
  const h = harness(async () => ({ messageId: 'm1' }));
  assert.strictEqual(await h.run(), 'sent');
  assert.strictEqual(await h.run(), 'already-sent');
  assert.strictEqual(h.sends, 1);
  assert.strictEqual(h.state.openwa_message_id, 'm1');
  assert.strictEqual(h.state.factory_notify_attempts, 1);
});

test('five failures mark the order failed and alert once', async () => {
  const h = harness(async () => { throw new Error('down'); });
  for (let i = 0; i < 4; i += 1) await assert.rejects(h.run(), /down/);
  assert.strictEqual(await h.run(), 'failed');
  assert.strictEqual(await h.run(), 'already-failed');
  assert.strictEqual(h.sends, 5);
  assert.strictEqual(h.alerts.length, 1);
  assert.strictEqual(h.state.factory_notify_last_error, 'down');
});

test('429 reschedules after retryAfterSeconds', async () => {
  const h = harness(async () => { throw Object.assign(new Error('limited'), { retryAfterSeconds: 90 }); });
  assert.strictEqual(await h.run(), 'rescheduled');
  assert.deepStrictEqual(h.delays, [90]);
});

test('cancelled orders are not sent', async () => {
  const h = harness(async () => ({}), { ...order, status: 'cancelled' });
  assert.strictEqual(await h.run(), 'skipped');
  assert.strictEqual(h.sends, 0);
});

test('webhook signature', () => {
  const body = Buffer.from('{"event":"session.status"}');
  const good = `sha256=${crypto.createHmac('sha256', 's3cret').update(body).digest('hex')}`;
  assert.ok(verifySignature(body, good, 's3cret'));
  assert.ok(!verifySignature(body, good, 'other'));
  assert.ok(!verifySignature(body, undefined, 's3cret'));
});

test('telegram alert is optional and never leaks the token', async () => {
  const logs = [];
  let calls = 0;
  const fetchImpl = async (url) => { calls += 1; throw new Error(url); };
  await alert('x', { env: {}, fetchImpl, log: (l) => logs.push(l) });
  assert.strictEqual(calls, 0);
  await alert('y', { env: { TELEGRAM_BOT_TOKEN: 'tok', TELEGRAM_CHAT_ID: '1' }, fetchImpl, log: (l) => logs.push(l) });
  assert.strictEqual(calls, 1);
  assert.ok(!logs.join(' ').includes('tok'));
});
