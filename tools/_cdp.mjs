/**
 * Thin CDP client used by the deployment automation.
 *
 * ## Why `ws` instead of the built-in WebSocket
 *
 * Node 26 ships a global `WebSocket`, but with Chrome 158 it fails the handshake
 * on a perfectly valid `webSocketDebuggerUrl` (the client errors before `open`).
 * The `ws` package negotiates the same connection correctly, and it is already a
 * transitive dependency of socket.io, so this adds nothing to the tree.
 *
 * The API is deliberately tiny: connect, evaluate, click, type, screenshot.
 */
import WebSocket from 'ws';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

export async function connect(cdpBase, tabHint = '') {
  const list = await (await fetch(`${cdpBase}/json/list`)).json();
  const pages = list.filter((t) => t.type === 'page');
  const page = tabHint ? pages.find((t) => t.url.includes(tabHint)) ?? pages.at(-1) : pages.at(-1);
  if (!page) throw new Error('no page target');

  const ws = new WebSocket(page.webSocketDebuggerUrl, { perMessageDeflate: false });
  await new Promise((resolve, reject) => {
    ws.once('open', resolve);
    ws.once('error', reject);
    setTimeout(() => reject(new Error('ws open timeout')), 15000);
  });

  let id = 1;
  const pending = new Map();
  ws.on('message', (raw) => {
    let msg;
    try {
      msg = JSON.parse(raw.toString());
    } catch {
      return;
    }
    if (msg.id && pending.has(msg.id)) {
      const { resolve, reject } = pending.get(msg.id);
      pending.delete(msg.id);
      msg.error ? reject(new Error(JSON.stringify(msg.error))) : resolve(msg.result);
    }
  });

  const send = (method, params = {}) =>
    new Promise((resolve, reject) => {
      const myId = id++;
      pending.set(myId, { resolve, reject });
      ws.send(JSON.stringify({ id: myId, method, params }));
      setTimeout(() => {
        if (pending.has(myId)) {
          pending.delete(myId);
          reject(new Error(`timeout ${method}`));
        }
      }, 45000);
    });

  const evaluate = async (expression) => {
    const r = await send('Runtime.evaluate', {
      expression,
      returnByValue: true,
      awaitPromise: false,
    });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.text ?? 'eval error');
    return r.result.value;
  };

  const state = async () =>
    JSON.parse(
      await evaluate(`JSON.stringify({
        url: location.href,
        title: document.title,
        text: document.body.innerText.replace(/\\s+/g, ' ').slice(0, 900)
      })`),
    );

  const inspect = async () =>
    JSON.parse(
      await evaluate(`JSON.stringify([...document.querySelectorAll('input,textarea,button,a,[role=button]')]
        .map((e) => {
          const b = e.getBoundingClientRect();
          if (b.width < 4 || b.height < 4) return null;
          return {
            tag: e.tagName.toLowerCase(),
            type: e.type || '',
            name: e.name || '',
            id: e.id || '',
            ph: e.placeholder || '',
            tid: e.getAttribute('data-testid') || '',
            text: (e.innerText || e.value || '').replace(/\\s+/g, ' ').trim().slice(0, 60),
            box: [Math.round(b.x), Math.round(b.y), Math.round(b.width), Math.round(b.height)],
          };
        })
        .filter(Boolean))`),
    );

  const click = async (x, y) => {
    await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y, button: 'none' });
    await sleep(50);
    await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
    await sleep(50);
    await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
  };

  const clickText = async (needle) => {
    const hit = await evaluate(`(() => {
      const want = ${JSON.stringify(needle)}.toLowerCase();
      const els = [...document.querySelectorAll('a,button,[role=button],input[type=submit],label')];
      const el = els.find((e) => {
        const t = (e.innerText || e.value || e.getAttribute('aria-label') || e.getAttribute('data-testid') || '').trim().toLowerCase();
        return t === want || t.includes(want);
      });
      if (!el) return null;
      el.scrollIntoView({ block: 'center' });
      const b = el.getBoundingClientRect();
      if (b.width < 2) return null;
      return JSON.stringify({ x: Math.round(b.x + b.width / 2), y: Math.round(b.y + b.height / 2), label: (el.innerText || '').trim().slice(0, 50) });
    })()`);
    if (!hit) throw new Error(`no element matching "${needle}"`);
    const { x, y, label } = JSON.parse(hit);
    await click(x, y);
    return label;
  };

  const fill = async (intoNeedle, value) => {
    const ok = await evaluate(`(() => {
      const want = ${JSON.stringify(intoNeedle)}.toLowerCase();
      const els = [...document.querySelectorAll('input,textarea')].filter((e) => {
        const b = e.getBoundingClientRect();
        return b.width > 20 && b.height > 6 && !e.disabled && e.type !== 'hidden';
      });
      // Match on any of placeholder/name/id/aria-label, and use `includes` on the
      // id too — GitHub's repo-name field is `repository-name-input`, so an exact
      // comparison against "repository-name" misses it.
      const el = want
        ? els.find((e) =>
            (e.placeholder || '').toLowerCase().includes(want) ||
            (e.name || '').toLowerCase().includes(want) ||
            (e.id || '').toLowerCase().includes(want) ||
            (e.getAttribute('aria-label') || '').toLowerCase().includes(want))
        : els[0];
      if (!el) return 'not-found';
      el.focus();
      const proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
      Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, ${JSON.stringify(value)});
      el.dispatchEvent(new Event('input', { bubbles: true }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
      return 'ok';
    })()`);
    if (ok !== 'ok') throw new Error(`could not fill "${intoNeedle}": ${ok}`);
  };

  const goto = async (url, waitMs = 6000) => {
    await send('Page.navigate', { url });
    await sleep(waitMs);
  };

  const screenshot = async (file) => {
    const { data } = await send('Page.captureScreenshot', { format: 'png' });
    const { writeFileSync } = await import('node:fs');
    writeFileSync(file, Buffer.from(data, 'base64'));
  };

  const close = () => ws.close();

  await send('Runtime.enable');
  await send('Page.enable');

  return { send, evaluate, state, inspect, click, clickText, fill, goto, screenshot, close, pageUrl: page.url };
}