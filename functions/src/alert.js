'use strict';

// Always logs; also posts to Telegram when both variables are set. Never throws.
async function alert(text, { env = process.env, fetchImpl = fetch, log = console.error } = {}) {
  log(text);
  const { TELEGRAM_BOT_TOKEN: token, TELEGRAM_CHAT_ID: chatId } = env;
  if (!token || !chatId) return;
  try {
    const response = await fetchImpl(`https://api.telegram.org/bot${token}/sendMessage`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ chat_id: chatId, text }),
      signal: AbortSignal.timeout(10000),
    });
    if (!response.ok) log(`Telegram alert failed: HTTP ${response.status}`);
  } catch (e) {
    log(`Telegram alert failed: ${e.name}`); // the URL holds the token, so no message
  }
}

module.exports = { alert };
