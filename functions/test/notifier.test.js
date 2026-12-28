'use strict';

const test = require('node:test');
const assert = require('node:assert');
const crypto = require('node:crypto');

const { normalizePhone, maskPhone, cleanParam, buildParameters, loadConfig, sendOrderToFactory } = require('../src/whatsappNotifier');
const { becameConfirmed, deliver } = require('../src/delivery');
const { verifySignature } = require('../src/security');
const { statusPatch, handleWebhook } = require('../src/webhook');
const { alert } = require('../src/alert');

const env = {
  WA_TOKEN: 'test-token',
  WA_PHONE_NUMBER_ID: '111',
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

test('config fails fast; dry run needs only the factory number', () => {
  assert.throws(() => loadConfig({}), /WA_TOKEN, WA_PHONE_NUMBER_ID, FACTORY_PHONE/);
  assert.ok(loadConfig({ FACTORY_PHONE: env.FACTORY_PHONE, WHATSAPP_DRY_RUN: 'true' }).dryRun);
  const config = loadConfig(env);
  assert.deepStrictEqual([config.version, config.templateName, config.templateLang], ['v23.0', 'new_order_factory', 'ar']);
});

test('parameters are single-line, capped and never empty', () => {
  assert.strictEqual(cleanParam('  a\n\tb     c ', 50), 'a b c');
  assert.strictEqual(cleanParam(' \n ', 50), '-');
  assert.strictEqual(cleanParam(undefined, 50), '-');
  assert.deepStrictEqual(buildParameters(order), ['abcdef12', 'سارة', 'هودي (أسود، L)×2', '120']);
  assert.deepStrictEqual(buildParameters({}), ['-', '-', '-', '-']);

  const item = { product_name: 'هودي', quantity: 1, embroidery_description: 'سطر\nثاني', design_image_url: `https://x.test/${'a'.repeat(400)}` };
  const long = buildParameters({ ...order, items: [item, item], notes: 'مستعجل' })[2];
  assert.ok(!long.includes('https://') && long.includes('سطر ثاني') && long.includes('ملاحظات: مستعجل'));
  const huge = buildParameters({ ...order, items: Array(100).fill(item) })[2];
  assert.ok(huge.length <= 750 && huge.includes('تفاصيل ناقصة'));
});

test('send posts the template to the Graph API', async () => {
  let call;
  const result = await sendOrderToFactory(order, {
    env,
    fetchImpl: async (url, options) => {
      call = { url, options };
      return { ok: true, status: 200, json: async () => ({ messages: [{ id: 'wamid.1' }] }) };
    },
  });
  assert.strictEqual(call.url, 'https://graph.facebook.com/v23.0/111/messages');
  assert.strictEqual(call.options.headers.Authorization, 'Bearer test-token');
  const body = JSON.parse(call.options.body);
  assert.strictEqual(body.to, '970590000000');
  assert.deepStrictEqual(body.template.language, { code: 'ar' });
  assert.strictEqual(body.template.components[0].parameters.length, 4);
  assert.strictEqual(result.messageId, 'wamid.1');
});

test('errors are classified and carry no secrets', async () => {
  const cases = [[401, 190, true], [400, 132001, true], [400, 131030, true], [400, 100, true],
    [400, 131042, false], [429, 130429, false], [503, undefined, false]];
  for (const [status, code, permanent] of cases) {
    const fetchImpl = reply(status, { error: { code, message: 'test-token 970590000000' } });
    await assert.rejects(sendOrderToFactory(order, { env, fetchImpl }), (e) => {
      assert.ok(!/test-token|970590000000/.test(e.message));
      assert.strictEqual(e.permanent, permanent, `${status}/${code}`);
      return true;
    });
  }
  const down = async () => { throw new TypeError('fetch failed'); };
  await assert.rejects(sendOrderToFactory(order, { env, fetchImpl: down }), (e) => !e.permanent);
  await assert.rejects(sendOrderToFactory(order, { env: {} }), (e) => e.permanent);
});

test('dry run sends nothing', async () => {
  const logs = [];
  const result = await sendOrderToFactory(order, {
    env: { ...env, WHATSAPP_DRY_RUN: 'true' },
    fetchImpl: () => assert.fail('must not call Meta'),
    log: (line) => logs.push(line),
  });
  assert.ok(result.dryRun);
  assert.ok(logs[0].includes('9705****0000') && !logs[0].includes('970590000000'));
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
  const h = { state: undefined, sends: 0, alerts: [] };
  h.run = () => deliver({
    getState: async () => h.state,
    saveState: async (patch) => { h.state = { ...h.state, ...patch }; },
    getOrder: async () => current,
    send: async (o) => { h.sends += 1; return send(o); },
    alert: async (text) => h.alerts.push(text),
  });
  return h;
}

test('an order is sent once', async () => {
  const h = harness(async () => ({ messageId: 'm1' }));
  assert.strictEqual(await h.run(), 'sent');
  assert.strictEqual(await h.run(), 'already-sent');
  assert.strictEqual(h.sends, 1);
  assert.strictEqual(h.state.wa_message_id, 'm1');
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

test('permanent errors fail at once', async () => {
  const h = harness(async () => { throw Object.assign(new Error('bad token'), { permanent: true }); });
  assert.strictEqual(await h.run(), 'failed');
  assert.strictEqual(h.sends, 1);
  assert.strictEqual(h.alerts.length, 1);
});

test('a dry run leaves the order sendable', async () => {
  const h = harness(async () => ({ dryRun: true }));
  assert.strictEqual(await h.run(), 'dry-run');
  assert.strictEqual(h.state, undefined);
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

test('webhook verification and signed status events', async () => {
  const run = async (req) => {
    const out = {};
    const res = {
      status: (code) => { out.code = code; return res; },
      type: () => res,
      send: (body) => { out.body = body; return out; },
    };
    let state = { wa_status: 'sent' };
    out.alerts = [];
    out.logs = [];
    await handleWebhook({ get: () => req.signature, ...req }, res, {
      appSecret: 's3cret',
      verifyToken: 'verify-me',
      applyStatus: async (status) => {
        if (status.id === 'boom') throw new Error('db down');
        const patch = statusPatch(state, status);
        state = { ...state, ...patch };
        return patch;
      },
      alert: async (text) => out.alerts.push(text),
      log: (line) => out.logs.push(line),
    });
    out.state = state;
    return out;
  };

  const query = { 'hub.mode': 'subscribe', 'hub.verify_token': 'verify-me', 'hub.challenge': '42' };
  assert.deepStrictEqual([(await run({ method: 'GET', query })).body, (await run({ method: 'GET', query })).code], ['42', 200]);
  assert.strictEqual((await run({ method: 'GET', query: { ...query, 'hub.verify_token': 'no' } })).code, 403);

  const failed = { id: 'wamid.1', status: 'failed', errors: [{ code: 131042 }] };
  const body = {
    entry: [{ changes: [{ value: {
      statuses: [{ id: 'boom', status: 'read' }, failed, failed, { id: 'wamid.1', status: 'delivered' }],
      messages: [{ from: '970590000000', type: 'text', text: { body: 'تمام' } }],
    } }] }],
  };
  const rawBody = Buffer.from(JSON.stringify(body));
  const signature = `sha256=${crypto.createHmac('sha256', 's3cret').update(rawBody).digest('hex')}`;
  const ok = await run({ method: 'POST', body, rawBody, signature });
  assert.strictEqual(ok.code, 200);
  assert.strictEqual(ok.state.wa_status, 'failed');
  assert.strictEqual(ok.state.factory_notify_failed, true);
  assert.strictEqual(ok.alerts.length, 1);
  assert.ok(ok.logs.some((l) => l.includes('9705****0000')));

  const forged = await run({ method: 'POST', body, rawBody, signature: 'sha256=00' });
  assert.strictEqual(forged.code, 401);
  assert.strictEqual(forged.state.wa_status, 'sent');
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
