'use strict';

const crypto = require('node:crypto');

function safeEqual(given, expected) {
  if (typeof given !== 'string' || !expected) return false;
  const a = Buffer.from(given);
  const b = Buffer.from(expected);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

// OpenWA signs the raw body: X-OpenWA-Signature: sha256=<hex HMAC>.
function verifySignature(rawBody, header, secret) {
  if (!secret || !rawBody) return false;
  return safeEqual(header, `sha256=${crypto.createHmac('sha256', secret).update(rawBody).digest('hex')}`);
}

module.exports = { safeEqual, verifySignature };
