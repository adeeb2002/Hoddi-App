'use strict';

// Posts a signed status event to a webhook, the way Meta does. Needs WA_APP_SECRET.
//   node --env-file=functions/.secret.local scripts/simulate-webhook.js <webhook-url> <wamid> [status]

const crypto = require('node:crypto');

const [url, id, status = 'delivered'] = process.argv.slice(2);
const secret = process.env.WA_APP_SECRET?.trim();
if (!url || !id || !secret) {
  console.error('Usage: simulate-webhook.js <webhook-url> <wamid> [sent|delivered|read|failed] (WA_APP_SECRET set)');
  process.exit(1);
}

const update = { id, status, ...(status === 'failed' && { errors: [{ code: 131000 }] }) };
const body = JSON.stringify({
  object: 'whatsapp_business_account',
  entry: [{ changes: [{ field: 'messages', value: { statuses: [update] } }] }],
});
fetch(url, {
  method: 'POST',
  headers: {
    'Content-Type': 'application/json',
    'X-Hub-Signature-256': `sha256=${crypto.createHmac('sha256', secret).update(body).digest('hex')}`,
  },
  body,
}).then(async (r) => console.log(r.status, await r.text()));
