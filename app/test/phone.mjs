// The installed app on a running Android emulator, against a running server: linking, choosing the
// sender, then real SMS with the app closed, without internet, and after a restart of the phone.
// The screen is read and touched from outside, as a person would. CI starts the emulator and the server.
import assert from 'node:assert/strict';

import { app, closeApp, open, restartPhone, screen, sees, sh, sleep, sleepPhone, sms, step, tap, until, wakePhone, wallet } from './emulator.mjs';

const base = 'http://127.0.0.1:8080';
async function api(method, path, key, body) {
  const r = await fetch(base + path, { method, headers: { Authorization: 'Bearer ' + key }, body: body && JSON.stringify(body) });
  const d = await r.json();
  assert.equal(r.status, 200, `${method} ${path}: ${JSON.stringify(d)}`);
  return d;
}
const store = await api('POST', '/v1/stores', process.env.ADMIN_KEY, { name: 'متجر الهاتف' });
let number = 100000000000;
/** A payment whose customer wrote the last 4 digits (of the transaction, or of the mobile the money came from), and the wallet's message for it. */
async function payment(reference, amount, byMobile = false) {
  number += 1111;
  const p = await api('POST', '/v1/payments', store.key, { reference, amount, accounts: [{ type: 'wallet', value: '01012345678' }] });
  await api('POST', `/v1/payments/${p.id}/claim`, store.key, { last4: byMobile ? '5678' : String(number).slice(-4) });
  return { id: p.id, sms: `تم استلام مبلغ ${amount / 100}.00 جنيه من 01012345678 احمد علي. رقم العملية ${number} رصيدك الحالي 1,250.50 جنيه` };
}
const status = async (p) => (await api('GET', `/v1/payments/${p.id}`, store.key)).status;
const paid = async (p, what, seconds = 60) => {
  const from = Date.now();
  await until(`${what}: paid`, seconds, async () => (await status(p)) === 'paid');
  step(`${what}: paid after ${Math.round((Date.now() - from) / 1000)} s`);
};

sh('settings put global hide_error_dialogs 1'); // the emulator's own home screen may hang and cover the app

// As Google's reviewer: an English phone, no store, no permission given. Then the trial is ended.
open();
await tap('Skip');
await tap('Try the app without linking');
await tap('Try a sample message');
await tap('Read the message');
await until('the sample order confirmed', 30, () => screen().some((n) => /Order OR-\d{4} confirmed/.test(n.text)));
await tap('OK');
await tap('Settings');
await tap('End the trial');
await tap('End');
await until('the linking page again', 30, () => screen().some((n) => n.text.includes('Scan the code')));
step('trial: a sample message confirmed a sample order');
sh(`cmd locale set-app-locales ${app} --locales ar-EG`); // the app alone, in Arabic

sms(wallet, 'رصيد محفظتك 500 جنيه'); // so the wallet is in the phone's messages
sh(`pm grant ${app} android.permission.POST_NOTIFICATIONS`);

const { code } = await api('POST', '/v1/pair-codes', store.key);
sh(`am start -a android.intent.action.VIEW -d 'cocopay://pair?server=http://10.0.2.2:8080&code=${code}'`);
await until('the store name in the question', 90, () => screen().some((n) => n.text.includes('متجر الهاتف')));
await tap('ربط الهاتف');
// As a merchant does it: the phone is linked first, and only then may it read messages. What the store
// sees must follow at once, not at the 15 minute check-in.
const phone = async () => (await api('GET', '/v1/devices', store.key)).data[0];
const reports = (what, sms, senders) => until(`the store to hear: ${what}`, 30, async () => {
  const h = (await phone())?.health;
  return h?.sms === sms && h?.senders === senders;
});
await reports('linked, nothing allowed yet', false, 0);
await tap('متابعة');
await tap('جهات الرسائل المعتمدة');
await tap('موافق'); // our own words, then the phone's question
await sees(/view SMS messages/);
await tap(/^allow$/i);
await sees('من يرسل رسائل الاستلام؟');
await reports('messages allowed', true, 0);
await tap(wallet);
await tap('حفظ (1)');
await until('the app says it reads', 30, () => screen().some((n) => n.text.includes('القراءة تعمل')));
await reports('the sender chosen', true, 1);
step(`linked: ${JSON.stringify(await phone())}`);

// The app closed: the home screen, and its page swept away from the recent apps.
closeApp();
const first = await payment('closed', 45000);
sms(wallet, first.sms);
await paid(first, 'app closed');

// The phone asleep and saving its battery, with no battery permission asked for.
await sleepPhone();
const asleep = await payment('asleep', 52000, true);
sms(wallet, asleep.sms);
await paid(asleep, 'phone asleep', 120);
wakePhone();

// What is not a transfer, and a sender nobody chose, confirm nothing.
const second = await payment('silent', 30000);
sms('2222', second.sms);
sms(wallet, 'رصيد محفظتك 300 جنيه. الحد المتبقي للاستلام هذا الشهر 60,000 جنيه');
sms(wallet, first.sms);
await sleep(15_000);
assert.equal(await status(second), 'pending', 'a sender nobody chose confirmed a payment');
assert.equal((await api('GET', '/v1/transfers', store.key)).data.length, 2, 'only the two transfers reached the server');
step('silent: nothing confirmed, nothing sent');

// No internet: the transfer waits on the phone and goes by itself when it is back.
sh('svc wifi disable; svc data disable');
await sleep(5_000);
sms(wallet, second.sms);
await sleep(10_000);
assert.equal(await status(second), 'pending', 'the phone was still online');
sh('svc wifi enable; svc data enable');
await paid(second, 'internet back', 120);

// The phone restarts and nobody opens the app.
await restartPhone();
const third = await payment('restart', 75000);
sms(wallet, third.sms);
await paid(third, 'after a restart', 180);

// Ten at once: each pays its own.
const many = [];
for (let i = 0; i < 10; i++) many.push(await payment(`many-${i}`, 10000 + i * 100));
for (const p of many) sms(wallet, p.sms);
for (const [i, p] of many.entries()) await paid(p, `together ${i + 1}`, 120);

// The permission taken back, then given again, in the phone's settings with the app behind.
const pages = () => until('the pages', 90, () => {
  const words = screen().map((n) => n.text);
  if (words.some((t) => t.includes('تخطّي'))) return tap('تخطّي').then(() => false);
  return words.some((t) => t.includes('جهات الرسائل المعتمدة'));
});
sh(`pm revoke ${app} android.permission.READ_SMS`);
await sleep(3000);
open();
await reports('messages closed in the settings', false, 1);
await pages();
sh('input keyevent KEYCODE_HOME');
sh(`pm grant ${app} android.permission.READ_SMS`);
await sleep(2000);
open();
await reports('messages allowed in the settings', true, 1);
step('settings: closing and allowing the messages reach the store at once');

// Removed by the store: the app stops and asks to be linked again.
await api('DELETE', `/v1/devices/${(await phone()).id}`, store.key);
open();
await until('the app to be unlinked', 90, () => {
  const words = screen().map((n) => n.text);
  if (words.some((t) => t.includes('تخطّي'))) return tap('تخطّي').then(() => false);
  return words.some((t) => t.includes('مسح الكود'));
});
step('removed: the app is unlinked');
