// The installed app on a running Android emulator, against a running server: linking, choosing the
// sender, then real SMS with the app closed, without internet, and after a restart of the phone.
// The screen is read and touched from outside, as a person would. CI starts the emulator and the server.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { setTimeout as sleep } from 'node:timers/promises';

const base = 'http://127.0.0.1:8080';
const app = 'com.cocoorders.coco_pay';
const wallet = '1111';
const adb = (...args) => execFileSync('adb', args, { encoding: 'utf8', timeout: 180_000 });
const sh = (command) => adb('shell', command);

async function api(method, path, key, body) {
  const r = await fetch(base + path, { method, headers: { Authorization: 'Bearer ' + key }, body: body && JSON.stringify(body) });
  const d = await r.json();
  assert.equal(r.status, 200, `${method} ${path}: ${JSON.stringify(d)}`);
  return d;
}
async function until(what, seconds, check) {
  for (const end = Date.now() + seconds * 1000; Date.now() < end; await sleep(1000)) {
    const got = await check();
    if (got) return got;
  }
  throw new Error(`waited ${seconds} s for: ${what}\non screen: ${screen().map((n) => n.text).filter(Boolean).join(' | ')}`);
}
/** Every element on the screen with its words and middle point. */
function screen() {
  try {
    sh('uiautomator dump /sdcard/ui.xml');
    const plain = (s) => s.replace(/&#10;/g, '\n').replace(/&quot;/g, '"').replace(/&amp;/g, '&');
    const seen = [...sh('cat /sdcard/ui.xml').matchAll(/<node [^>]*>/g)].map(([n]) => {
      const at = (k) => plain(n.match(new RegExp(` ${k}="([^"]*)"`))?.[1] ?? '');
      const [x1, y1, x2, y2] = at('bounds').match(/\d+/g).map(Number);
      return { text: at('text') || at('content-desc'), x: (x1 + x2) / 2, y: (y1 + y2) / 2 };
    });
    // The emulator's own home screen may hang on a busy machine and cover the app with a question.
    const hung = seen.some((n) => n.text.includes("isn't responding")) && seen.find((n) => n.text === 'Close app');
    if (hung) sh(`input tap ${hung.x} ${hung.y}`);
    return hung ? [] : seen;
  } catch {
    return []; // the screen was moving
  }
}
async function tap(text) {
  const n = await until(`«${text}» on the screen`, 60, () => screen().filter((n) => n.text.includes(text)).at(-1));
  await sleep(700); // its entrance ends
  sh(`input tap ${n.x} ${n.y}`);
}
const step = (text) => console.log(`${new Date().toISOString().slice(11, 19)} ${text}`);

const store = await api('POST', '/v1/stores', process.env.ADMIN_KEY, { name: 'متجر الهاتف' });
let number = 100000000000;
/** A payment whose customer wrote the last 4 digits, and the wallet's message for it. */
async function payment(reference, amount) {
  number += 1111;
  const p = await api('POST', '/v1/payments', store.key, { reference, amount, accounts: [{ type: 'wallet', value: '01012345678' }] });
  await api('POST', `/v1/payments/${p.id}/claim`, store.key, { last4: String(number).slice(-4) });
  return { id: p.id, sms: `تم استلام مبلغ ${amount / 100}.00 جنيه من 01012345678 احمد علي. رقم العملية ${number} رصيدك الحالي 1,250.50 جنيه` };
}
const sms = (from, text) => adb('emu', 'sms', 'send', from, text);
const status = async (p) => (await api('GET', `/v1/payments/${p.id}`, store.key)).status;
const paid = async (p, what, seconds = 60) => {
  const from = Date.now();
  await until(`${what}: paid`, seconds, async () => (await status(p)) === 'paid');
  step(`${what}: paid after ${Math.round((Date.now() - from) / 1000)} s`);
};

sh('settings put global hide_error_dialogs 1'); // the emulator's own home screen may hang and cover the app

// As Google's reviewer: an English phone, no store, no permission given. Then the trial is ended.
sh(`monkey -p ${app} -c android.intent.category.LAUNCHER 1`);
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
for (const p of ['READ_SMS', 'RECEIVE_SMS', 'POST_NOTIFICATIONS']) sh(`pm grant ${app} android.permission.${p}`);

const { code } = await api('POST', '/v1/pair-codes', store.key);
sh(`am start -a android.intent.action.VIEW -d 'cocopay://pair?server=http://10.0.2.2:8080&code=${code}'`);
await until('the store name in the question', 90, () => screen().some((n) => n.text.includes('متجر الهاتف')));
await tap('ربط الهاتف');
await tap('متابعة'); // the permissions, all given
await tap('جهات الرسائل المعتمدة');
await tap(wallet);
await tap('حفظ (1)');
await until('the app says it reads', 30, () => screen().some((n) => n.text.includes('القراءة تعمل')));
const phone = async () => (await api('GET', '/v1/devices', store.key)).data[0];
step(`linked: ${JSON.stringify(await phone())}`);

// The app closed: the home screen, and its page swept away from the recent apps.
sh('input keyevent KEYCODE_HOME');
const task = sh('am stack list').match(new RegExp(`taskId=(\\d+): ${app}`))?.[1];
assert.ok(task, 'the app has a page to close');
sh(`am stack remove ${task}`);
const first = await payment('closed', 45000);
sms(wallet, first.sms);
await paid(first, 'app closed');

// The phone asleep and saving its battery, with no battery permission asked for.
sh('dumpsys battery unplug; input keyevent KEYCODE_SLEEP; dumpsys deviceidle force-idle');
assert.match(sh('dumpsys deviceidle get deep'), /IDLE/, 'the phone is in deep sleep');
const asleep = await payment('asleep', 52000);
sms(wallet, asleep.sms);
await paid(asleep, 'phone asleep', 120);
sh('dumpsys deviceidle unforce; dumpsys battery reset; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard');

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
adb('reboot');
adb('wait-for-device');
await until('the phone to start', 300, () => { try { return sh('getprop sys.boot_completed').trim() === '1'; } catch { return false; } });
await sleep(20_000);
const third = await payment('restart', 75000);
sms(wallet, third.sms);
await paid(third, 'after a restart', 180);

// Ten at once: each pays its own.
const many = [];
for (let i = 0; i < 10; i++) many.push(await payment(`many-${i}`, 10000 + i * 100));
for (const p of many) sms(wallet, p.sms);
for (const [i, p] of many.entries()) await paid(p, `together ${i + 1}`, 120);

// Removed by the store: the app stops and asks to be linked again.
await api('DELETE', `/v1/devices/${(await phone()).id}`, store.key);
sh(`monkey -p ${app} -c android.intent.category.LAUNCHER 1`);
await until('the app to be unlinked', 90, () => {
  const words = screen().map((n) => n.text);
  if (words.some((t) => t.includes('تخطّي'))) return tap('تخطّي').then(() => false);
  return words.some((t) => t.includes('مسح الكود'));
});
step('removed: the app is unlinked');
