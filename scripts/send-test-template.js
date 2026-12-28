'use strict';

// Sends ONE REAL template message with sample data to FACTORY_PHONE (unless WHATSAPP_DRY_RUN=true).
//   node --env-file=functions/.env --env-file=functions/.secret.local scripts/send-test-template.js

const { sendOrderToFactory } = require('../functions/src/whatsappNotifier');

sendOrderToFactory({
  sync_id: 'test0001',
  customer_name: 'تجربة',
  items: [{ product_name: 'هودي', product_color: 'أسود', size: 'L', quantity: 1 }],
  total_price: 1,
}).then((result) => {
  console.log(result.dryRun ? 'Dry run: nothing sent' : `Accepted for ${result.maskedPhone}: ${result.messageId}`);
}).catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});
