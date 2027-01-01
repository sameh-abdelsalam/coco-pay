// What the trials on an Android emulator share: the screen is read and touched from outside, as a
// person would.
import { execFileSync } from 'node:child_process';
import { setTimeout as sleep } from 'node:timers/promises';

export { sleep };
export const app = 'com.cocoorders.coco_pay';
export const wallet = '1111';
export const adb = (...args) => execFileSync('adb', args, { encoding: 'utf8', timeout: 180_000, maxBuffer: 64 << 20 });
export const sh = (command) => adb('shell', command);
export const sms = (from, text) => adb('emu', 'sms', 'send', from, text);
export const step = (text) => console.log(`${new Date().toISOString().slice(11, 19)} ${text}`);
export const open = () => sh(`monkey -p ${app} -c android.intent.category.LAUNCHER 1`);

export async function until(what, seconds, check) {
  for (const end = Date.now() + seconds * 1000; Date.now() < end; await sleep(1000)) {
    const got = await check();
    if (got) return got;
  }
  throw new Error(`waited ${seconds} s for: ${what}\non screen: ${screen().map((n) => n.text).filter(Boolean).join(' | ')}`);
}

/** Every element on the screen with its words and middle point. */
export function screen() {
  try {
    sh('rm -f /sdcard/ui.xml; uiautomator dump /sdcard/ui.xml'); // a dump that fails must not leave the screen before it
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

const has = (n, text) => (text instanceof RegExp ? text.test(n.text) : n.text.includes(text));
export const sees = (text, seconds = 60) => until(`«${text}» on the screen`, seconds, () => screen().find((n) => has(n, text)));

export async function tap(text) {
  // Touched only once it stands still: a sheet still rising had its button under the phone's Home button.
  let last;
  const n = await until(`«${text}» standing still on the screen`, 60, () => {
    const [before, now] = [last, screen().filter((n) => has(n, text)).at(-1)];
    last = now;
    return now && before && now.x === before.x && now.y === before.y && now;
  });
  sh(`input tap ${n.x} ${n.y}`);
}
/** Swept away from the recent apps, as a person closes it. */
export function closeApp() {
  sh('input keyevent KEYCODE_HOME');
  const task = sh('am stack list').match(new RegExp(`taskId=(\\d+): ${app}`))?.[1];
  if (!task) throw new Error('the app has no page to close');
  sh(`am stack remove ${task}`);
}
export async function restartPhone() {
  adb('reboot');
  adb('wait-for-device');
  await until('the phone to start', 300, () => { try { return sh('getprop sys.boot_completed').trim() === '1'; } catch { return false; } });
  await sleep(20_000);
}
/** The screen off, on battery, in the deepest sleep Android has. */
export async function sleepPhone() {
  sh('svc power stayon false; dumpsys battery unplug; dumpsys deviceidle enable');
  await until('deep sleep', 30, () => {
    sh('input keyevent KEYCODE_SLEEP; dumpsys deviceidle force-idle');
    return sh('dumpsys deviceidle get deep').includes('IDLE');
  });
}
export const wakePhone = () => sh('dumpsys deviceidle unforce; dumpsys battery reset; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard');
