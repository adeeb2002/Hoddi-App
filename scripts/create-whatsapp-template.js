'use strict';

// Submits the factory order template for Meta's review. Needs WA_TOKEN and WA_WABA_ID.
//   node --env-file=functions/.env --env-file=functions/.secret.local scripts/create-whatsapp-template.js

const { TEMPLATE, DEFAULT_API_VERSION } = require('../functions/src/whatsappNotifier');

async function main(env = process.env) {
  const missing = ['WA_TOKEN', 'WA_WABA_ID'].filter((name) => !env[name]?.trim());
  if (missing.length) throw new Error(`Missing configuration: ${missing.join(', ')}`);

  const response = await fetch(
    `https://graph.facebook.com/${env.WA_API_VERSION?.trim() || DEFAULT_API_VERSION}/${env.WA_WABA_ID.trim()}/message_templates`,
    {
      method: 'POST',
      headers: { Authorization: `Bearer ${env.WA_TOKEN.trim()}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: env.WA_TEMPLATE_NAME?.trim() || 'new_order_factory',
        language: env.WA_TEMPLATE_LANG?.trim() || 'ar',
        category: 'UTILITY',
        parameter_format: 'positional',
        components: [{ type: 'BODY', text: TEMPLATE.body, example: { body_text: [TEMPLATE.example] } }],
      }),
      signal: AbortSignal.timeout(10000),
    },
  );
  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    const e = body.error ?? {};
    throw new Error(`HTTP ${response.status} code ${e.code}/${e.error_subcode ?? '-'}: ${e.error_user_msg ?? e.message}`);
  }
  console.log(`Submitted: id ${body.id}, status ${body.status}, category ${body.category}`);
}

main().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});
