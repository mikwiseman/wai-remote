import './style.css';
import {b64,unb64,bytes,identity,keyID,sign,verify,proof} from './crypto';
import type {Identity} from './crypto';
import type {HostState,Mode,Operation,Point,Stroke} from './protocol';
import {iceConfiguration} from './ice';
import {installQRScanner} from './qr';

interface SavedMac { id: string; name: string; invitation: string }
const SAVED_KEY = 'wai-saved-computers';

function loadSaved(): SavedMac[] {
  try {
    const raw = localStorage.getItem(SAVED_KEY);
    if (raw) {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) return parsed.filter((c): c is SavedMac => c && typeof c.id === 'string' && typeof c.invitation === 'string' && typeof c.name === 'string');
    }
    const legacy = localStorage.getItem('wai-last-host');
    if (legacy) {
      const u = new URL(legacy);
      const id = new URLSearchParams(u.hash.slice(1)).get('host') ?? '';
      if (id) {
        const migrated = [{ id, name: 'Мой Mac', invitation: legacy }];
        localStorage.setItem(SAVED_KEY, JSON.stringify(migrated));
        return migrated;
      }
    }
  } catch { /* ignore storage errors */ }
  return [];
}

function storeSaved(list: SavedMac[]) {
  try { localStorage.setItem(SAVED_KEY, JSON.stringify(list)); } catch { /* ignore */ }
}

let savedComputers: SavedMac[] = loadSaved();
let addingNew = savedComputers.length === 0;

document.querySelector<HTMLDivElement>('#app')!.innerHTML = `
  <section id="welcome" class="welcome">
    <header class="wordmark">
      <div class="brand-mark" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="M5 19L16 8M7 8H16V17"/><circle cx="19" cy="5" r="2.4" class="mark-dot"/></svg></div>
      <span>wai remote</span>
    </header>
    <div id="emptyHero" class="hero">
      <div class="brand-mark-lg" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="M5 19L16 8M7 8H16V17"/><circle cx="19" cy="5" r="2.2" class="mark-dot"/></svg></div>
      <h1>ваш Mac. под рукой.</h1>
      <p class="subtitle">Подключитесь один раз — потом достаточно одного нажатия.</p>
    </div>
    <div id="savedSection" class="hidden">
      <div class="section-head">
        <h1>компьютеры</h1>
        <button id="toggleAdd" type="button" class="btn">+ добавить</button>
      </div>
    </div>
    <div id="savedList" class="saved-list hidden"></div>
    <form id="connectForm" class="composer">
      <textarea id="invite" rows="2" placeholder="Вставьте ссылку приглашения с Mac" spellcheck="false" autocomplete="off"></textarea>
      <div class="composer-meta">
        <label for="deviceName">это устройство</label>
        <input id="deviceName" type="text" maxlength="50" value="Мой браузер" autocomplete="off">
      </div>
      <div class="composer-actions">
        <button id="connect" class="btn btn-primary" type="submit">подключиться</button>
        <button id="scanQR" type="button" class="btn" title="Сканировать QR-код">QR-код</button>
      </div>
      <a id="openNative" class="hidden" href="#">открыть в приложении WAI Remote</a>
    </form>
    <div id="statusCard" class="status-card hidden">
      <p id="connectStatus" class="status-text" role="status"></p>
      <div class="status-actions">
        <button id="switchHere" type="button" class="btn btn-primary hidden">подключиться здесь</button>
        <button id="cancelRetry" type="button" class="btn btn-quiet hidden">отменить</button>
      </div>
    </div>
  </section>

  <section id="session" class="session hidden">
    <div class="float-top">
      <div class="session-pill glass-dark">
        <button id="disconnect" class="pill-icon-btn" title="Отключиться" aria-label="Отключиться">✕</button>
        <span id="sessionName">Mac</span>
        <span id="connectionLabel" class="connection-label" role="status"></span>
      </div>
      <button id="fit" class="btn glass-dark hidden" title="Вернуть масштаб 100%">100%</button>
    </div>

    <div id="pauseBanner" class="pause-banner glass-dark hidden" role="status">Управление приостановлено на Mac</div>

    <main id="viewport" class="viewport">
      <div id="screen" class="screen" aria-label="Удалённый экран">
        <video id="video" autoplay muted playsinline></video>
        <canvas id="ink" aria-label="Удалённый экран Mac" tabindex="0"></canvas>
      </div>
      <div id="waiting" class="waiting">Подключаем экран…</div>
    </main>

    <div id="typingPanel" class="typing-panel glass-dark hidden">
      <textarea id="typing" rows="1" autocomplete="off" autocapitalize="off" spellcheck="false" placeholder="Печатайте текст для Mac…"></textarea>
      <button id="hideKeyboard" class="dock-btn active">Готово</button>
    </div>

    <div class="float-dock-wrap">
      <div id="actionsMenu" class="actions-menu glass-dark hidden" role="menu"></div>
      <nav class="dock glass-dark" aria-label="Управление">
        <div id="controlBar" class="tools">
          <button id="actionsBtn" class="dock-btn" aria-haspopup="menu" aria-expanded="false" title="Действия на Mac">⌘ Действия</button>
          <button id="keyboard" class="dock-btn icon-only" title="Клавиатура" aria-label="Клавиатура">⌨</button>
        </div>
        <div id="drawTools" class="tools hidden" role="group" aria-label="Рисование">
          <select id="tool" aria-label="Инструмент">
            <option value="pen">Перо</option>
            <option value="marker">Маркер</option>
            <option value="arrow">Стрелка</option>
            <option value="laser">Лазер</option>
            <option value="eraser">Ластик</option>
            <option value="select">Выделить</option>
          </select>
          <button id="color" class="color" aria-label="Цвет: коралловый" title="Следующий цвет"></button>
          <select id="width" aria-label="Толщина">
            <option value="2">Тонко</option>
            <option value="4" selected>Средне</option>
            <option value="8">Толсто</option>
          </select>
          <button id="deleteObject" class="dock-btn hidden" title="Удалить объект">Удалить</button>
          <span class="dock-sep"></span>
          <button id="undo" class="dock-btn icon-only" title="Отменить" aria-label="Отменить">↶</button>
          <button id="redo" class="dock-btn icon-only" title="Повторить" aria-label="Повторить">↷</button>
          <button id="clear" class="dock-btn" title="Очистить рисунки">Очистить</button>
          <button id="finishDraw" class="dock-btn active">Готово</button>
        </div>
      </nav>
    </div>
  </section>`;

function el<T extends HTMLElement = HTMLElement>(id: string) { return document.getElementById(id) as T; }
const video = el<HTMLVideoElement>('video'), canvas = el<HTMLCanvasElement>('ink'), ctx = canvas.getContext('2d')!;
const typing = el<HTMLTextAreaElement>('typing');
const colors = ['#E05A47', '#2B77D1', '#E3AE32', '#4A9B71'];
let colorIndex = 0;
let touchMode: 'direct' | 'trackpad' = 'direct';
let device: Identity;
let ws: WebSocket | undefined, pc: RTCPeerConnection | undefined, channel: RTCDataChannel | undefined;
let host: HostState | undefined, mode: Mode = 'control', generation = 0, sequence = 0;
let hostKey = '', hostID = '', hostName = 'Mac', pairSecret = '', nonce = '', connectionToken = 0;
let heartbeat: number | undefined, ping: number | undefined, connectTimeout: number | undefined;
let retryTimer: number | undefined, interruptionTimer: number | undefined, retryDelay = 1000, recoveryURL: string | undefined, lastReply = 0, hasHeartbeatAck = false;
let busyTakeoverURL: string | undefined, busySessionID: string | undefined, userInitiatedConnect = false;
let strokes = new Map<string, Stroke>(), snapshot: Map<string, Stroke> | undefined, preview: Stroke | undefined;
let pendingStrokes = new Map<string, Stroke>();
let selectedID: string | undefined, erasePoint: Point | undefined;
const erasingIDs = new Set<string>(), pendingEraseIDs = new Set<string>();
let live = false, zoom = 1, lastCursor: Point = { x: .5, y: .5 }, activePointer: number | undefined;
let currentStrokeID: string | undefined;
let laserTrail: Array<Point & { time: number }> = [], laserFrame = 0;
const touchPointers = new Map<number, { x: number; y: number }>();
let touchStart: { x: number; y: number; t: number } | undefined, dragging = false, dragButton = 0, longPress: number | undefined;
let pinchDistance = 0, pinchZoom = 1, touchMoved = false;
let navigationGesture: 'pending' | 'pan' | 'zoom' | undefined, navigationStart: Point | undefined;
let invalidated = false;
let lastPress: { x: number; y: number; t: number; button: number; count: number } | undefined;

function clickCount(event: PointerEvent, button: number) {
  const now = performance.now(), slop = event.pointerType === 'touch' ? 22 : 4;
  const count = lastPress && lastPress.button === button && now - lastPress.t <= 500 && Math.hypot(event.clientX - lastPress.x, event.clientY - lastPress.y) <= slop ? Math.min(lastPress.count + 1, 3) : 1;
  lastPress = { x: event.clientX, y: event.clientY, t: now, button, count };
  return count;
}
const pressedPhysical = new Set<string>();

function renderHome() {
  const hasSaved = savedComputers.length > 0;
  el('emptyHero').classList.toggle('hidden', hasSaved);
  el('savedSection').classList.toggle('hidden', !hasSaved);
  el('savedList').classList.toggle('hidden', !hasSaved);
  el('connectForm').classList.toggle('hidden', hasSaved && !addingNew);
  el('toggleAdd').textContent = addingNew ? 'скрыть' : '+ добавить';
  const list = el('savedList');
  list.innerHTML = '';
  for (const computer of savedComputers) {
    const card = document.createElement('div');
    card.className = 'computer-card';
    const main = document.createElement('button');
    main.type = 'button';
    main.className = 'computer-main';
    main.innerHTML = `
      <span class="computer-icon" aria-hidden="true"><svg viewBox="0 0 20 20"><rect x="2.5" y="3.5" width="15" height="10" rx="1.5"/><path d="M7 16.5H13M10 13.5V16.5"/></svg></span>
      <span class="computer-meta">
        <div class="computer-name"></div>
      </span>
      <svg class="computer-arrow" viewBox="0 0 16 16" aria-hidden="true"><path d="M2 14L14 2M4 2H14V12"/></svg>`;
    main.querySelector('.computer-name')!.textContent = computer.name;
    main.addEventListener('click', () => {
      el<HTMLTextAreaElement>('invite').value = computer.invitation;
      hostName = computer.name;
      void connect({ retrying: false, userInitiated: true });
    });
    const forget = document.createElement('button');
    forget.type = 'button';
    forget.className = 'card-forget';
    forget.title = 'Забыть этот Mac';
    forget.setAttribute('aria-label', `Забыть ${computer.name}`);
    forget.textContent = '✕';
    forget.addEventListener('click', () => {
      savedComputers = savedComputers.filter(c => c.id !== computer.id);
      storeSaved(savedComputers);
      if (!savedComputers.length) addingNew = true;
      renderHome();
    });
    card.append(main, forget);
    list.append(card);
  }
}

el('toggleAdd').addEventListener('click', () => {
  addingNew = !addingNew;
  renderHome();
  if (addingNew) el<HTMLTextAreaElement>('invite').focus();
});

function rememberSaved(id: string, name: string, invitation: string) {
  const cleaned = name.trim().slice(0, 60) || 'Мой Mac';
  const idx = savedComputers.findIndex(c => c.id === id);
  const entry: SavedMac = { id, name: cleaned, invitation };
  if (idx >= 0) savedComputers[idx] = entry;
  else savedComputers.unshift(entry);
  storeSaved(savedComputers);
  localStorage.setItem('wai-last-host', invitation);
  addingNew = false;
  renderHome();
}

function updateConnectButton() {
  const text = el<HTMLTextAreaElement>('invite').value.trim();
  el<HTMLButtonElement>('connect').disabled = !text;
  const link = el<HTMLAnchorElement>('openNative'); link.classList.add('hidden');
  void invitationURL(text).then(url => {
    if (el<HTMLTextAreaElement>('invite').value.trim() !== text) return;
    link.href = 'wai-remote://connect?invite=' + encodeURIComponent(url.href);
    link.classList.remove('hidden');
  }).catch(() => {});
}

async function invitationURL(text: string) {
  if (text.length > 8192) throw new Error('Приглашение слишком длинное.');
  let url = new URL(text.trim());
  if (url.protocol === 'wai-remote:') {
    const entries = [...url.searchParams.entries()];
    if (url.hostname !== 'connect' || url.username || url.password || url.port || url.pathname || url.hash || entries.length !== 1 || entries[0][0] !== 'invite') throw new Error('Некорректное приглашение.');
    url = new URL(entries[0][1]);
  }
  if (url.href.length > 4096 || url.username || url.password || url.search || !['http:', 'https:'].includes(url.protocol)) throw new Error('Некорректное приглашение.');
  if (url.origin !== location.origin || url.pathname.replace(/\/$/, '') !== location.pathname.replace(/\/$/, '')) throw new Error('Откройте приглашение в браузере по указанному в нём адресу.');
  const fields = new URLSearchParams(url.hash.slice(1)), names = [...fields.keys()];
  if (new Set(names).size !== names.length) throw new Error('Некорректное приглашение.');
  const key = fields.get('key') ?? '', hostParam = fields.get('host') ?? '', secret = fields.get('secret');
  if (!key || unb64(key).length !== 65 || await keyID(key) !== hostParam || (secret !== null && unb64(secret).length !== 32)) throw new Error('Ссылка повреждена. Скопируйте новое приглашение на Mac.');
  return url;
}

el('invite').addEventListener('input', updateConnectButton);
function readInvitation() {
  if (location.hash) {
    el<HTMLTextAreaElement>('invite').value = location.href;
    history.replaceState(null, '', location.pathname);
    addingNew = true;
    renderHome();
    updateConnectButton();
  }
}
if (location.hash) { readInvitation(); }
window.addEventListener('hashchange', readInvitation);
renderHome();
updateConnectButton();

const scanQR = installQRScanner(async text => {
  try { return (await invitationURL(text)).href; } catch { return undefined; }
}, invitation => {
  el<HTMLTextAreaElement>('invite').value = invitation;
  updateConnectButton();
  void connect({ retrying: false, userInitiated: true });
});
el('scanQR').addEventListener('click', () => { void scanQR(); });
el<HTMLInputElement>('deviceName').value = localStorage.getItem('wai-device-name') || (matchMedia('(pointer:coarse)').matches ? 'Мой телефон' : 'Мой браузер');

function status(text: string) {
  el('connectStatus').textContent = text;
  el('connectionLabel').textContent = text;
  el('statusCard').classList.toggle('hidden', !text && !busySessionID);
}

class RetryableConnectionError extends Error {}

function fail(error: unknown) {
  cleanup();
  status(error instanceof Error && !(error instanceof TypeError) && !(error instanceof DOMException) && !(error instanceof SyntaxError) && !(error instanceof RangeError)
    ? error.message : 'Не удалось подключиться. Проверьте приглашение и повторите попытку.');
  el<HTMLButtonElement>('connect').disabled = false;
}

function recover(text: string) {
  const target = recoveryURL;
  if (!target) { fail(new Error(text + ' Попробуйте подключиться снова.')); return; }
  const keepUserIntent = !live && userInitiatedConnect;
  cleanup(false); status(text); el<HTMLButtonElement>('connect').disabled = true;
  el('cancelRetry').classList.remove('hidden');
  const delay = retryDelay; retryDelay = Math.min(15000, retryDelay * 2);
  retryTimer = window.setTimeout(() => {
    retryTimer = undefined;
    el<HTMLTextAreaElement>('invite').value = target;
    void connect({ retrying: true, userInitiated: keepUserIntent });
  }, delay);
}

function cleanup(cancelRecovery = true) {
  clearTimeout(retryTimer); retryTimer = undefined;
  clearTimeout(interruptionTimer); interruptionTimer = undefined;
  if (cancelRecovery) { recoveryURL = undefined; retryDelay = 1000; }
  if (cancelRecovery && ws?.readyState === WebSocket.OPEN) { signal('close'); }
  busyTakeoverURL = undefined; busySessionID = undefined; userInitiatedConnect = false;
  el('switchHere').classList.add('hidden');
  hasHeartbeatAck = false; el('cancelRetry').classList.add('hidden');
  connectionToken++; live = false; host = undefined; invalidated = false;
  clearInterval(heartbeat); clearInterval(ping); clearTimeout(connectTimeout); clearTimeout(longPress);
  channel?.close(); channel = undefined; pc?.close(); pc = undefined; ws?.close(); ws = undefined;
  video.srcObject = null; strokes.clear(); pendingStrokes.clear(); preview = undefined; snapshot = undefined;
  activePointer = undefined; currentStrokeID = undefined; touchPointers.clear(); dragging = false;
  pressedPhysical.clear(); selectedID = undefined; erasingIDs.clear(); pendingEraseIDs.clear(); laserTrail = [];
  closeActionsMenu();
  el('session').classList.add('hidden'); el('welcome').classList.remove('hidden');
  el<HTMLButtonElement>('connect').disabled = false; el('typingPanel').classList.add('hidden');
  el('fit').classList.add('hidden');
}

function signal(type: string, body?: unknown) { if (ws?.readyState === WebSocket.OPEN) ws.send(JSON.stringify({ type, body })); }

el('cancelRetry').addEventListener('click', () => { cleanup(); status(''); });
el('switchHere').addEventListener('click', () => {
  if (!busyTakeoverURL || !busySessionID) return;
  const url = busyTakeoverURL, sid = busySessionID;
  el<HTMLTextAreaElement>('invite').value = url;
  void connect({ retrying: false, userInitiated: false, replaceSessionID: sid });
});
el('connectForm').addEventListener('submit', event => {
  event.preventDefault();
  void connect({ retrying: false, userInitiated: true });
});

async function connect(opts: { retrying?: boolean; userInitiated?: boolean; replaceSessionID?: string } = {}) {
  const { retrying = false, userInitiated = true, replaceSessionID } = opts;
  cleanup(!retrying);
  const token = connectionToken;
  userInitiatedConnect = userInitiated;
  try {
    const url = await invitationURL(el<HTMLTextAreaElement>('invite').value);
    if (token !== connectionToken) return;
    const fragment = new URLSearchParams(url.hash.slice(1));
    hostKey = fragment.get('key') ?? '';
    hostID = fragment.get('host') ?? '';
    pairSecret = fragment.get('secret') ?? '';
    const existing = savedComputers.find(c => c.id === hostID);
    hostName = existing?.name ?? 'Mac';
    if (!pairSecret) recoveryURL = url.href;
    el('cancelRetry').classList.remove('hidden');
    el<HTMLButtonElement>('connect').disabled = true;
    status(`Подключаемся к ${hostName}…`);
    device = await identity(); if (token !== connectionToken) return;
    const name = el<HTMLInputElement>('deviceName').value.trim() || 'Моё устройство';
    localStorage.setItem('wai-device-name', name);
    const socket = new WebSocket(new URL('signal', location.href).href.replace(/^http/, 'ws')); ws = socket;
    connectTimeout = window.setTimeout(() => { if (token === connectionToken) recover('Ожидаем Mac…'); }, pairSecret ? 110000 : 30000);
    socket.onmessage = async event => {
      if (token !== connectionToken) return;
      try {
        if (typeof event.data !== 'string' || event.data.length > 180000) throw new Error('Некорректный ответ сервера');
        const m = JSON.parse(event.data);
        if (m.type === 'challenge') {
          const signature = await sign(device, 'wai-remote/signal/v1', bytes(`viewer\n${hostID}\n${device.id}\n${m.nonce}`));
          if (token === connectionToken) socket.send(JSON.stringify({ type: 'hello', role: 'viewer', hostID, peerID: device.id, publicKey: device.publicKey, signature, iceVersion: 2 }));
        } else if (m.type === 'ready') {
          ping = window.setInterval(() => signal('ping'), 20000);
          await createOffer(name, token, iceConfiguration(m.ice), replaceSessionID);
        } else if (m.type === 'answer' && m.from === hostID) {
          const payload = unb64(m.body.payload);
          if (!await verify(hostKey, 'wai-remote/answer/v1', payload, m.body.signature)) throw new Error('Ключ Mac не совпал. Подключение остановлено.');
          const answer = JSON.parse(new TextDecoder().decode(payload));
          if (token !== connectionToken) return;
          if (answer.nonce !== nonce || answer.hostID !== hostID || answer.peerID !== device.id) throw new Error('Ответ не относится к этому подключению');
          await pc!.setRemoteDescription({ type: 'answer', sdp: answer.sdp });
          if (typeof answer.name === 'string' && answer.name.trim()) hostName = answer.name.trim().slice(0, 60);
          status(answer.lab ? 'Проверка изображения' : 'Подключаем экран…');
          const saved = new URL(location.pathname, location.origin);
          saved.hash = new URLSearchParams({ host: hostID, key: hostKey }).toString();
          rememberSaved(hostID, hostName, saved.href);
          el<HTMLTextAreaElement>('invite').value = saved.href;
          pairSecret = ''; recoveryURL = saved.href;
        } else if (m.type === 'reject') {
          const reason = m.body?.reason;
          if (reason === 'network') { recover('Восстанавливаем соединение…'); return; }
          if (reason === 'busy') {
            let offeredSession: string | undefined;
            if (m.body?.payload && m.body?.signature && m.from === hostID) {
              const data = unb64(m.body.payload);
              const ok = data.length <= 2048 && await verify(hostKey, 'wai-remote/busy/v1', data, m.body.signature);
              if (!ok) throw new Error('Подлинность Mac не подтверждена.');
              const parsed = JSON.parse(new TextDecoder().decode(data));
              if (parsed.hostID !== hostID || parsed.peerID !== device.id || parsed.nonce !== nonce) throw new Error('Подлинность Mac не подтверждена.');
              if (typeof parsed.sessionID === 'string' && parsed.sessionID.length > 0 && parsed.sessionID.length <= 128) {
                offeredSession = parsed.sessionID;
              }
            }
            const saved = new URL(location.pathname, location.origin);
            saved.hash = new URLSearchParams({ host: hostID, key: hostKey }).toString();
            if (userInitiatedConnect && offeredSession) {
              el<HTMLTextAreaElement>('invite').value = saved.href;
              void connect({ retrying: false, userInitiated: false, replaceSessionID: offeredSession });
              return;
            }
            cleanup();
            if (offeredSession) {
              busyTakeoverURL = saved.href;
              busySessionID = offeredSession;
              el('switchHere').classList.remove('hidden');
              el('cancelRetry').classList.remove('hidden');
              status(`${hostName} подключён к другому устройству.`);
            } else {
              status(`${hostName} занят другим устройством. Отключитесь там и повторите.`);
            }
            return;
          }
          if (reason === 'session-replaced') {
            cleanup(); status('Управление перенесено на другое устройство.'); return;
          }
          throw new Error(reason === 'new-invite-required' ? 'Откройте доступ на Mac и создайте новую ссылку.' : 'Подключение отклонено на Mac.');
        } else if (m.type === 'unavailable') { recover('Ожидаем Mac…'); return; }
      } catch (error) {
        if (token === connectionToken) {
          if (error instanceof RetryableConnectionError) recover(error.message);
          else fail(error);
        }
      }
    };
    socket.onerror = () => { if (token === connectionToken && !live) recover('Сервер временно недоступен…'); };
    socket.onclose = () => { if (token === connectionToken && !live) recover('Восстанавливаем соединение…'); };
  } catch (error) {
    if (token === connectionToken) {
      if (error instanceof RetryableConnectionError) recover(error.message);
      else fail(error);
    }
  }
}

async function createOffer(name: string, token: number, configuration: RTCConfiguration, replaceSessionID?: string) {
  const peer = new RTCPeerConnection(configuration); pc = peer;
  peer.addTransceiver('video', { direction: 'recvonly' });
  const data = peer.createDataChannel('interaction', { ordered: true }); channel = data;
  data.onmessage = event => { if (token === connectionToken) receive(event.data); };
  data.onclose = () => { if (token === connectionToken) recover('Восстанавливаем соединение…'); };
  peer.ontrack = event => { if (token !== connectionToken) return; video.srcObject = event.streams[0] ?? new MediaStream([event.track]); void video.play().catch(() => {}); };
  peer.onconnectionstatechange = () => {
    if (token !== connectionToken) return;
    if (peer.connectionState === 'failed') recover('Восстанавливаем соединение…');
    if (peer.connectionState === 'disconnected') {
      lift(); invalidated = true; el('connectionLabel').textContent = 'Восстанавливаем…';
      if (!interruptionTimer) interruptionTimer = window.setTimeout(() => { if (token === connectionToken) recover('Восстанавливаем соединение…'); }, 5000);
    }
  };
  await peer.setLocalDescription(await peer.createOffer());
  await new Promise<void>((resolve, reject) => {
    const started = performance.now();
    function finish() {
      clearInterval(timer); peer.removeEventListener('icegatheringstatechange', change);
      if (peer.localDescription?.sdp.includes('a=candidate:')) resolve();
      else reject(new RetryableConnectionError('Ищем сетевой маршрут…'));
    }
    function change() { if (peer.iceGatheringState === 'complete') finish(); }
    const timer = window.setInterval(() => {
      const elapsed = performance.now() - started, sdp = peer.localDescription?.sdp ?? '';
      const usable = configuration.iceTransportPolicy === 'relay' ? sdp.includes(' typ relay') : sdp.includes('a=candidate:');
      if (elapsed >= 12000 || elapsed >= 2000 && usable) finish();
    }, 100);
    peer.addEventListener('icegatheringstatechange', change); change();
  });
  if (token !== connectionToken) return;
  nonce = b64(crypto.getRandomValues(new Uint8Array(32)));
  const obj: Record<string, unknown> = { hostID, peerID: device.id, publicKey: device.publicKey, nonce, expiresAt: Date.now() + 100000, name, sdp: peer.localDescription!.sdp, lateInput: true };
  if (replaceSessionID) obj.replaceSessionID = replaceSessionID;
  const payload = bytes(JSON.stringify(obj));
  const body = { payload: b64(payload), signature: await sign(device, 'wai-remote/offer/v1', payload), proof: pairSecret ? await proof(pairSecret, payload) : undefined };
  if (token !== connectionToken) return;
  signal('offer', body);
  status(pairSecret ? 'Подтвердите подключение на Mac один раз.' : `Подключаемся к ${hostName}…`);
}

function send(type: string, fields: Record<string, unknown> = {}): boolean {
  if (!host || !channel || channel.readyState !== 'open' || invalidated) return false;
  if (type === 'pointer' && fields.action === 'move' && channel.bufferedAmount > 16384) return false;
  if (channel.bufferedAmount > 128000) { invalidated = true; channel.close(); return false; }
  const op: Operation = {
    v: 1, type, sessionID: host.sessionID, controllerEpoch: host.controllerEpoch, inputEpoch: host.inputEpoch, modeGeneration: generation,
    surfaceID: host.surface.id, geometryRevision: host.surface.revision, layerEpoch: host.layerEpoch, operationID: crypto.randomUUID(), sequence: sequence++, ...fields
  };
  channel.send(JSON.stringify(op));
  return true;
}

function sendSystemAction(action: string, target?: string) {
  if (!host || mode !== 'control' || !host.permissions.control) return;
  send('systemAction', target ? { action, key: target } : { action });
}

function receive(raw: unknown) {
  if (typeof raw !== 'string' || raw.length > 65000) { fail(new Error('Некорректное сообщение Mac')); return; }
  try {
    const m = JSON.parse(raw); lastReply = performance.now();
    if (m.type === 'heartbeatAck') { hasHeartbeatAck = true; return; }
    if (m.type === 'state') {
      clearTimeout(interruptionTimer); interruptionTimer = undefined; retryDelay = 1000;
      const next = m.state as HostState;
      if (!Number.isSafeInteger(next.inputEpoch) || next.surface.width <= 0 || next.surface.height <= 0 || next.surface.width > 32768 || next.surface.height > 32768) throw new Error('Некорректный экран');
      const changed = !host || next.inputEpoch !== host.inputEpoch || next.sessionID !== host.sessionID || next.controllerEpoch !== host.controllerEpoch;
      const layerChanged = host && host.layerEpoch !== next.layerEpoch;
      if (changed) { sequence = next.nextSequence; generation = next.modeGeneration; mode = next.mode; cancelGesture(false); pendingStrokes.clear(); }
      else { sequence = Math.max(sequence, next.nextSequence); if (next.modeGeneration >= generation) { generation = next.modeGeneration; mode = next.mode; } }
      if (layerChanged) { cancelGesture(false); pendingStrokes.clear(); }
      host = next; invalidated = false;
      if (!live) {
        live = true; clearTimeout(connectTimeout);
        el('welcome').classList.add('hidden'); el('session').classList.remove('hidden');
        el('sessionName').textContent = hostName;
        heartbeat = window.setInterval(() => {
          if (document.hidden) return;
          if (hasHeartbeatAck && performance.now() - lastReply > 8000) recover('Восстанавливаем соединение…');
          else send('heartbeat');
        }, 500);
        send('heartbeat');
      }
      updateMode(); layout();
      el('connectionLabel').textContent = m.lab ? 'Тест' : !next.permissions.control ? 'Только просмотр' : next.independentPointer ? 'Независимая мышь' : '';
    } else if (m.type === 'ink') {
      const op = m.op; const id = op.strokeID as string;
      if (op.type === 'strokeBegin') strokes.set(id, { id, author: m.author, tool: op.tool, color: op.color, width: op.width, points: op.points, complete: false });
      if (op.type === 'strokeAppend') { const s = strokes.get(id); if (s) { if (s.tool === 'arrow') s.points = [s.points[0], op.points.at(-1)]; else s.points.push(...op.points); } }
      if (op.type === 'strokeEnd') { const s = strokes.get(id); if (s) s.complete = true; pendingStrokes.delete(id); }
      if (op.type === 'strokeCancel') { strokes.delete(id); pendingStrokes.delete(id); }
      render();
    } else if (m.type === 'laser') { if (activePointer === undefined) showLaser(m.point); }
    else if (m.type === 'snapshotBegin') { snapshot = new Map(); }
    else if (m.type === 'snapshotStroke') { snapshot?.set(m.stroke.id, m.stroke); }
    else if (m.type === 'snapshotPoints') { snapshot?.get(m.id)?.points.push(...m.points); }
    else if (m.type === 'snapshotEnd') {
      if (snapshot) { for (const stroke of snapshot.values()) stroke.complete = true; strokes = snapshot; snapshot = undefined; }
      pendingEraseIDs.clear(); if (selectedID && !strokes.has(selectedID)) selectedID = undefined; updateTools(); render();
    }
  } catch (error) { fail(error); }
}

function closeActionsMenu() {
  el('actionsMenu').classList.add('hidden');
  el('actionsBtn').setAttribute('aria-expanded', 'false');
}

function renderActionsMenu() {
  const menu = el('actionsMenu');
  menu.innerHTML = '';
  const canControl = !!host && mode === 'control' && host.permissions.control;

  function addItem(label: string, onClick: () => void, hint = '', enabled = true) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'menu-item';
    btn.disabled = !enabled;
    btn.innerHTML = `<span></span>${hint ? `<span class="menu-hint"></span>` : ''}`;
    btn.firstElementChild!.textContent = label;
    if (hint) btn.lastElementChild!.textContent = hint;
    btn.addEventListener('click', () => { closeActionsMenu(); onClick(); });
    menu.append(btn);
  }
  function addDivider() { const d = document.createElement('div'); d.className = 'menu-divider'; menu.append(d); }
  function addLabel(text: string) { const d = document.createElement('div'); d.className = 'menu-label'; d.textContent = text; menu.append(d); }

  if (canControl) {
    addLabel('Mac');
    addItem('Spotlight', () => sendSystemAction('spotlight'), '⌘Space');
    addItem('Показать / скрыть Dock', () => sendSystemAction('dock'), '⌥⌘D');
    addItem('Mission Control', () => sendSystemAction('missionControl'));
    addItem('Предыдущее приложение', () => sendSystemAction('appSwitcher'), '⌘Tab');
    addItem('Пространство влево', () => sendSystemAction('spaceLeft'), '⌃←');
    addItem('Пространство вправо', () => sendSystemAction('spaceRight'), '⌃→');

    if (host?.displays && host.displays.length > 1) {
      addDivider();
      addLabel('Монитор');
      host.displays.forEach((d, idx) => {
        const active = host?.surface.id === d.id;
        addItem(d.name || `Монитор ${idx + 1}`, () => sendSystemAction('display', d.id), active ? '✓' : '');
      });
    }

    addDivider();
    addItem('Правый клик', () => {
      send('pointer', { action: 'down', ...lastCursor, button: 2 });
      send('pointer', { action: 'up', ...lastCursor, button: 2 });
    });
    if (matchMedia('(pointer:coarse)').matches) {
      addItem(touchMode === 'direct' ? 'Режим трекпада' : 'Режим касания', () => {
        touchMode = touchMode === 'direct' ? 'trackpad' : 'direct';
      });
    }
    if (!host?.surface.id.startsWith('window:')) {
      addItem('Независимая мышь', () => {
        sendSystemAction('pointerMode', host?.independentPointer ? 'system' : 'independent');
      }, host?.independentPointer ? 'Вкл' : 'Выкл');
    }
  }

  if (host?.permissions.annotate && mode !== 'paused') {
    if (menu.children.length) addDivider();
    addItem('Рисовать поверх экрана', () => switchMode('draw'));
  }
}

el('actionsBtn').addEventListener('click', event => {
  event.stopPropagation();
  const menu = el('actionsMenu');
  if (menu.classList.contains('hidden')) {
    renderActionsMenu();
    menu.classList.remove('hidden');
    el('actionsBtn').setAttribute('aria-expanded', 'true');
  } else {
    closeActionsMenu();
  }
});
document.addEventListener('click', event => {
  if (!el('actionsMenu').classList.contains('hidden') && !el('actionsMenu').contains(event.target as Node) && event.target !== el('actionsBtn')) {
    closeActionsMenu();
  }
});

function updateMode() {
  const drawing = mode === 'draw';
  el('controlBar').classList.toggle('hidden', drawing);
  el('drawTools').classList.toggle('hidden', !drawing);
  el('keyboard').classList.toggle('hidden', !host?.permissions.control);
  el('pauseBanner').classList.toggle('hidden', mode !== 'paused');
  canvas.classList.toggle('drawing', drawing);
  if (!drawing) selectedID = undefined;
  closeActionsMenu();
  updateTools();
  if (mode !== 'control') { typing.blur(); el('typingPanel').classList.add('hidden'); }
}

function switchMode(next: Mode) {
  if (!host || mode === 'paused' || (next === 'draw' && !host.permissions.annotate)) return;
  cancelGesture(true); mode = next; generation++; send('mode', { mode: next }); updateMode();
}

el('finishDraw').onclick = () => switchMode('control');
el('tool').onchange = () => { cancelGesture(true); selectedID = undefined; updateTools(); render(); };
el('deleteObject').onclick = () => { if (selectedID) eraseObjects([selectedID]); };
el('undo').onclick = () => { cancelGesture(true); send('undo'); };
el('redo').onclick = () => { cancelGesture(true); send('redo'); };
el('clear').onclick = () => { cancelGesture(true); send('clear'); };
el('color').onclick = () => {
  colorIndex = (colorIndex + 1) % colors.length;
  el('color').style.backgroundColor = colors[colorIndex];
  el('color').setAttribute('aria-label', 'Цвет: ' + ['коралловый', 'синий', 'жёлтый', 'зелёный'][colorIndex]);
};
el('disconnect').onclick = () => { release(); cleanup(); status(''); };
el('fit').onclick = () => { zoom = 1; layout(); };
el('keyboard').onclick = () => { if (mode === 'control') { el('typingPanel').classList.remove('hidden'); typing.focus(); } };
el('hideKeyboard').onclick = () => { typing.blur(); el('typingPanel').classList.add('hidden'); };

function layout() {
  if (!host) return;
  const area = el('viewport'), screen = el('screen'), ratio = host.surface.width / host.surface.height;
  const width = Math.max(1, Math.min(area.clientWidth, area.clientHeight * ratio)) * zoom;
  screen.style.width = width + 'px'; screen.style.height = width / ratio + 'px';
  const dpr = Math.min(devicePixelRatio, 2);
  canvas.width = Math.round(width * dpr); canvas.height = Math.round(width / ratio * dpr);
  el('fit').classList.toggle('hidden', zoom <= 1.01);
  if (zoom > 1.01) el('fit').textContent = `${Math.round(zoom * 100)}%`;
  render();
}
new ResizeObserver(layout).observe(el('viewport'));
video.addEventListener('loadeddata', () => el('waiting').classList.add('hidden'));

function paint(stroke: Stroke) {
  if (!stroke.points.length || !host) return;
  ctx.beginPath(); ctx.strokeStyle = stroke.color; ctx.fillStyle = stroke.color; ctx.globalAlpha = stroke.tool === 'marker' ? .32 : 1;
  ctx.lineWidth = stroke.width * canvas.width / host.surface.width * (stroke.tool === 'marker' ? 3 : 1);
  ctx.lineCap = 'round'; ctx.lineJoin = 'round';
  const points = stroke.points; ctx.moveTo(points[0].x * canvas.width, points[0].y * canvas.height);
  for (const point of points.slice(1)) ctx.lineTo(point.x * canvas.width, point.y * canvas.height);
  if (points.length === 1) ctx.lineTo(points[0].x * canvas.width + .1, points[0].y * canvas.height);
  ctx.stroke();
  if (stroke.tool === 'arrow' && points.length > 1) {
    const a = points[0], b = points.at(-1)!;
    const x = b.x * canvas.width, y = b.y * canvas.height;
    const angle = Math.atan2((b.y - a.y) * canvas.height, (b.x - a.x) * canvas.width);
    const len = Math.max(10 * devicePixelRatio, ctx.lineWidth * 4);
    ctx.beginPath(); ctx.moveTo(x - len * Math.cos(angle - .45), y - len * Math.sin(angle - .45)); ctx.lineTo(x, y); ctx.lineTo(x - len * Math.cos(angle + .45), y - len * Math.sin(angle + .45)); ctx.stroke();
  }
  ctx.globalAlpha = 1;
}

function render() {
  ctx.clearRect(0, 0, canvas.width, canvas.height);
  for (const stroke of strokes.values()) if (!pendingStrokes.has(stroke.id) && preview?.id !== stroke.id && !erasingIDs.has(stroke.id) && !pendingEraseIDs.has(stroke.id)) paint(stroke);
  for (const stroke of pendingStrokes.values()) if (preview?.id !== stroke.id) paint(stroke);
  if (preview) paint(preview);
  if (selectedID) { const stroke = strokes.get(selectedID); if (stroke && !pendingEraseIDs.has(selectedID)) paintSelection(stroke); }
  const now = performance.now(); laserTrail = laserTrail.filter(p => now - p.time < 800);
  for (const p of laserTrail) { ctx.globalAlpha = 1 - (now - p.time) / 800; ctx.fillStyle = colors[0]; ctx.beginPath(); ctx.arc(p.x * canvas.width, p.y * canvas.height, Math.max(3, 5 * canvas.width / (host?.surface.width ?? 1280)), 0, 2 * Math.PI); ctx.fill(); }
  ctx.globalAlpha = 1;
  if (laserTrail.length && !laserFrame) laserFrame = requestAnimationFrame(() => { laserFrame = 0; render(); });
}

function showLaser(p: Point) { laserTrail.push({ ...p, time: performance.now() }); if (laserTrail.length > 50) laserTrail.shift(); render(); }

function updateTools() {
  const tool = el<HTMLSelectElement>('tool').value, inkTool = ['pen', 'marker', 'arrow'].includes(tool);
  el('color').classList.toggle('hidden', !inkTool); el('width').classList.toggle('hidden', !inkTool);
  el('deleteObject').classList.toggle('hidden', !selectedID);
  canvas.classList.toggle('selecting', mode === 'draw' && tool === 'select');
}

function segmentDistance(p: Point, a: Point, b: Point) {
  const dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy;
  const t = length ? Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length)) : 0;
  return Math.hypot(p.x - a.x - t * dx, p.y - a.y - t * dy);
}

function hitObject(p: Point): Stroke | undefined {
  if (!host) return;
  const r = canvas.getBoundingClientRect(), point = { x: p.x * r.width, y: p.y * r.height };
  for (const stroke of [...strokes.values()].reverse()) {
    if (stroke.author !== device.id || !stroke.complete || erasingIDs.has(stroke.id) || pendingEraseIDs.has(stroke.id)) continue;
    const pts = stroke.points.map(q => ({ x: q.x * r.width, y: q.y * r.height }));
    const width = stroke.width * r.width / host.surface.width * (stroke.tool === 'marker' ? 3 : 1), radius = 10 + width / 2;
    if (pts.length === 1 && Math.hypot(point.x - pts[0].x, point.y - pts[0].y) <= radius) return stroke;
    if (stroke.tool === 'arrow' && pts.length > 1) {
      const a = pts[0], b = pts.at(-1)!, angle = Math.atan2(b.y - a.y, b.x - a.x), length = Math.max(10, width * 4);
      pts.push({ x: b.x - length * Math.cos(angle - .45), y: b.y - length * Math.sin(angle - .45) }, b, { x: b.x - length * Math.cos(angle + .45), y: b.y - length * Math.sin(angle + .45) });
    }
    for (let i = 1; i < pts.length; i++) if (segmentDistance(point, pts[i - 1], pts[i]) <= radius) return stroke;
  }
}

function eraseAt(p: Point) {
  const from = erasePoint ?? p, r = canvas.getBoundingClientRect();
  const steps = Math.max(1, Math.ceil(Math.hypot((p.x - from.x) * r.width, (p.y - from.y) * r.height) / 5));
  for (let i = 1; i <= steps && erasingIDs.size < 50; i++) {
    const hit = hitObject({ x: from.x + (p.x - from.x) * i / steps, y: from.y + (p.y - from.y) * i / steps });
    if (hit) erasingIDs.add(hit.id);
  }
  erasePoint = p; render();
}

function eraseObjects(ids: string[]) {
  if (mode !== 'draw' || !ids.length) return;
  if (send('erase', { strokeIDs: ids })) { for (const id of ids) pendingEraseIDs.add(id); selectedID = undefined; updateTools(); render(); }
}

function paintSelection(stroke: Stroke) {
  if (!stroke.points.length) return;
  let left = 1, top = 1, right = 0, bottom = 0;
  for (const p of stroke.points) { left = Math.min(left, p.x); top = Math.min(top, p.y); right = Math.max(right, p.x); bottom = Math.max(bottom, p.y); }
  const scale = canvas.width / canvas.getBoundingClientRect().width, padding = 12 * scale;
  ctx.save(); ctx.strokeStyle = '#2B77D1'; ctx.lineWidth = 1.5 * scale; ctx.setLineDash([5 * scale, 4 * scale]);
  ctx.strokeRect(left * canvas.width - padding, top * canvas.height - padding, (right - left) * canvas.width + padding * 2, (bottom - top) * canvas.height + padding * 2);
  ctx.restore();
}

function snapEdge(v: number) { return v <= 0.003 ? 0 : v >= 0.997 ? 1 : v; }
function locationPoint(event: PointerEvent): Point {
  const r = canvas.getBoundingClientRect();
  return {
    x: snapEdge(Math.min(1, Math.max(0, (event.clientX - r.left) / r.width))),
    y: snapEdge(Math.min(1, Math.max(0, (event.clientY - r.top) / r.height)))
  };
}

function cancelGesture(notify: boolean) {
  clearTimeout(longPress);
  if (currentStrokeID && notify) send('strokeCancel', { strokeID: currentStrokeID });
  if (dragging && notify) send('pointer', { action: 'up', ...lastCursor, button: dragButton });
  if (activePointer !== undefined && canvas.hasPointerCapture(activePointer)) canvas.releasePointerCapture(activePointer);
  activePointer = undefined; currentStrokeID = undefined; preview = undefined; dragging = false;
  touchPointers.clear(); touchStart = undefined; navigationGesture = undefined; navigationStart = undefined;
  erasingIDs.clear(); erasePoint = undefined; render();
}

function release() { if (host && live) { cancelGesture(true); send('release'); invalidated = true; pressedPhysical.clear(); } }
function lift() { if (host && live) { cancelGesture(true); for (const key of pressedPhysical) send('key', { action: 'up', key, modifiers: [] }); pressedPhysical.clear(); } }

canvas.addEventListener('contextmenu', event => event.preventDefault());
canvas.addEventListener('pointerdown', event => {
  closeActionsMenu();
  if (!host || mode === 'paused' || invalidated) return; event.preventDefault();
  canvas.setPointerCapture(event.pointerId);
  if (event.pointerType === 'touch') {
    touchPointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (touchPointers.size >= 2) {
      clearTimeout(longPress); erasingIDs.clear(); erasePoint = undefined; activePointer = undefined; touchStart = undefined; touchMoved = true;
      if (currentStrokeID && preview) { pendingStrokes.set(preview.id, preview); send('strokeEnd', { strokeID: currentStrokeID }); preview = undefined; currentStrokeID = undefined; render(); }
      if (dragging) { send('pointer', { action: 'up', ...lastCursor, button: 0 }); dragging = false; }
      const p = [...touchPointers.values()];
      pinchDistance = Math.hypot(p[0].x - p[1].x, p[0].y - p[1].y); pinchZoom = zoom;
      navigationGesture = 'pending'; navigationStart = { x: (p[0].x + p[1].x) / 2, y: (p[0].y + p[1].y) / 2 };
      return;
    }
  }
  activePointer = event.pointerId;
  if (mode === 'draw') {
    canvas.focus({ preventScroll: true }); const tool = el<HTMLSelectElement>('tool').value;
    if (tool === 'select') { selectedID = hitObject(locationPoint(event))?.id; updateTools(); render(); return; }
    selectedID = undefined; updateTools();
    if (tool === 'eraser') { eraseAt(locationPoint(event)); return; }
    if (tool === 'laser') { const p = locationPoint(event); showLaser(p); send('laser', p as unknown as Record<string, unknown>); return; }
    const p = locationPoint(event); currentStrokeID = crypto.randomUUID();
    preview = { id: currentStrokeID, author: device.id, tool: el<HTMLSelectElement>('tool').value as Stroke['tool'], color: colors[colorIndex], width: Number(el<HTMLSelectElement>('width').value), points: [p], complete: false };
    if (!send('strokeBegin', { strokeID: preview.id, tool: preview.tool, color: preview.color, width: preview.width, points: [p] })) { cancelGesture(false); return; }
    render();
  } else if (event.pointerType === 'touch') {
    touchStart = { x: event.clientX, y: event.clientY, t: performance.now() }; touchMoved = false;
    if (touchMode === 'direct') lastCursor = locationPoint(event);
    longPress = window.setTimeout(() => { if (touchPointers.size === 1 && mode === 'control') { dragging = true; dragButton = 0; send('pointer', { action: 'down', ...lastCursor, button: 0 }); } }, 400);
  } else {
    if (!matchMedia('(pointer:coarse)').matches) { el('typingPanel').classList.add('hidden'); typing.focus({ preventScroll: true }); }
    lastCursor = locationPoint(event);
    send('pointer', { action: 'down', ...lastCursor, button: event.button, modifiers: modifiers(event), clickCount: clickCount(event, event.button) });
    dragging = true; dragButton = event.button;
  }
});

canvas.addEventListener('pointermove', event => {
  if (!host || mode === 'paused' || invalidated) return;
  const old = touchPointers.get(event.pointerId);
  if (old) {
    touchPointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (touchPointers.size >= 2) {
      const p = [...touchPointers.values()]; const distance = Math.hypot(p[0].x - p[1].x, p[0].y - p[1].y);
      if (navigationGesture === 'pending') {
        if (pinchDistance && Math.abs(distance / pinchDistance - 1) > .08) navigationGesture = 'zoom';
        else if (navigationStart && Math.hypot((p[0].x + p[1].x) / 2 - navigationStart.x, (p[0].y + p[1].y) / 2 - navigationStart.y) > 8) navigationGesture = 'pan';
        else return;
      }
      if (navigationGesture === 'zoom') { zoom = Math.max(1, Math.min(3, pinchZoom * distance / pinchDistance)); layout(); }
      else if (mode === 'control') send('pointer', { action: 'scroll', ...lastCursor, deltaX: (old.x - event.clientX) * 1.5, deltaY: (old.y - event.clientY) * 1.5 });
      else { el('viewport').scrollLeft += old.x - event.clientX; el('viewport').scrollTop += old.y - event.clientY; }
      return;
    }
    if (navigationGesture) return;
  }
  if (mode === 'draw' && el<HTMLSelectElement>('tool').value === 'eraser' && activePointer === event.pointerId) { eraseAt(locationPoint(event)); }
  else if (mode === 'draw' && el<HTMLSelectElement>('tool').value === 'laser' && activePointer === event.pointerId) { const p = locationPoint(event); showLaser(p); send('laser', p as unknown as Record<string, unknown>); }
  else if (mode === 'draw' && preview && activePointer === event.pointerId) {
    const points = (event.getCoalescedEvents?.() ?? [event]).map(locationPoint); if (!points.length) points.push(locationPoint(event));
    if (preview.tool === 'arrow') preview.points = [preview.points[0], points.at(-1)!]; else preview.points.push(...points);
    for (let start = 0; start < points.length; start += 128) send('strokeAppend', { strokeID: preview.id, points: points.slice(start, start + 128) });
    render();
  } else if (mode === 'control') {
    if (old) {
      if (touchStart && Math.hypot(event.clientX - touchStart.x, event.clientY - touchStart.y) > 6) { touchMoved = true; if (!dragging) clearTimeout(longPress); }
      if (touchMode === 'direct') lastCursor = locationPoint(event);
      else { const r = canvas.getBoundingClientRect(); lastCursor = { x: Math.min(1, Math.max(0, lastCursor.x + (event.clientX - old.x) / r.width)), y: Math.min(1, Math.max(0, lastCursor.y + (event.clientY - old.y) / r.height)) }; }
    } else if (event.pointerType !== 'touch') lastCursor = locationPoint(event); else return;
    send('pointer', { action: 'move', ...lastCursor, modifiers: modifiers(event) });
  }
});

canvas.addEventListener('pointerup', event => {
  clearTimeout(longPress); const count = touchPointers.size; touchPointers.delete(event.pointerId);
  if (!touchPointers.size) { navigationGesture = undefined; navigationStart = undefined; }
  if (activePointer === event.pointerId) {
    if (mode === 'draw' && el<HTMLSelectElement>('tool').value === 'eraser') { const ids = [...erasingIDs]; erasingIDs.clear(); erasePoint = undefined; eraseObjects(ids); }
    else if (preview) { const stroke = preview; pendingStrokes.set(stroke.id, stroke); send('strokeEnd', { strokeID: stroke.id }); preview = undefined; currentStrokeID = undefined; }
    else if (mode === 'control' && count < 2) {
      if (event.pointerType === 'touch' && !dragging && !touchMoved && touchStart && performance.now() - touchStart.t < 500) {
        send('pointer', { action: 'down', ...lastCursor, button: 0, clickCount: clickCount(event, 0) });
        send('pointer', { action: 'up', ...lastCursor, button: 0 });
      } else if (dragging) send('pointer', { action: 'up', ...lastCursor, button: event.pointerType === 'touch' ? 0 : event.button, modifiers: modifiers(event) });
    }
    activePointer = undefined; dragging = false; touchStart = undefined;
  }
  if (canvas.hasPointerCapture(event.pointerId)) canvas.releasePointerCapture(event.pointerId);
  render();
});

canvas.addEventListener('pointercancel', () => lift());
canvas.addEventListener('wheel', event => {
  if (mode === 'control' && host) {
    event.preventDefault();
    send('pointer', { action: 'scroll', ...locationPoint(event as unknown as PointerEvent), deltaX: Math.max(-2000, Math.min(2000, event.deltaX)), deltaY: Math.max(-2000, Math.min(2000, event.deltaY)), modifiers: modifiers(event) });
  }
}, { passive: false });

function sendText(text: string) {
  if (text.includes('\0')) return;
  let chunk = '';
  for (const scalar of text) {
    if (chunk.length + scalar.length > 4096) { if (!send('text', { text: chunk })) return; chunk = ''; }
    chunk += scalar;
  }
  if (chunk) send('text', { text: chunk });
}
let composing = false, skipComposition: string | undefined;
typing.addEventListener('compositionstart', () => { composing = true; });
typing.addEventListener('compositionend', event => { composing = false; if (mode === 'control' && event.data) { sendText(event.data); skipComposition = event.data; } typing.value = ''; });
typing.addEventListener('beforeinput', event => {
  if (mode !== 'control' || composing || event.isComposing) return;
  if (event.inputType === 'insertText' || event.inputType === 'insertFromPaste' || event.inputType === 'insertCompositionText') {
    event.preventDefault(); if (event.data && event.data !== skipComposition) sendText(event.data); skipComposition = undefined; typing.value = '';
  }
  if (event.inputType === 'deleteContentBackward' || event.inputType === 'insertLineBreak' || event.inputType === 'insertParagraph') {
    event.preventDefault(); const key = event.inputType === 'deleteContentBackward' ? 'Backspace' : 'Enter';
    send('key', { action: 'down', key, modifiers: [] }); send('key', { action: 'up', key, modifiers: [] });
  }
});
typing.addEventListener('paste', event => { event.preventDefault(); const text = event.clipboardData?.getData('text/plain'); if (mode === 'control' && text) sendText(text); });
const modifiers = (event: KeyboardEvent | MouseEvent) => [event.metaKey ? 'Meta' : '', event.ctrlKey ? 'Control' : '', event.altKey ? 'Alt' : '', event.shiftKey ? 'Shift' : ''].filter(Boolean);
typing.addEventListener('keydown', event => {
  if (mode !== 'control' || composing || event.isComposing || event.key === 'Dead' || event.key === 'Unidentified') return;
  if (event.key.length > 1 || event.metaKey || event.ctrlKey || event.altKey) {
    if (event.code === 'KeyV' && (event.metaKey || event.ctrlKey)) return;
    event.preventDefault(); if (send('key', { action: 'down', key: event.code, modifiers: modifiers(event) })) pressedPhysical.add(event.code);
  }
});
typing.addEventListener('keyup', event => {
  if (pressedPhysical.has(event.code)) { event.preventDefault(); send('key', { action: 'up', key: event.code, modifiers: modifiers(event) }); pressedPhysical.delete(event.code); }
});
document.addEventListener('keydown', event => {
  if (!live || mode !== 'draw') return;
  if ((event.metaKey || event.ctrlKey) && event.code === 'KeyZ') { event.preventDefault(); cancelGesture(true); send(event.shiftKey ? 'redo' : 'undo'); }
  else if (event.key === 'Delete' || event.key === 'Backspace') { event.preventDefault(); if (selectedID) eraseObjects([selectedID]); }
  else if (event.key === 'Escape') { event.preventDefault(); if (activePointer !== undefined) { cancelGesture(true); } else if (selectedID) { selectedID = undefined; updateTools(); render(); } else switchMode('control'); }
});
window.addEventListener('blur', () => lift());
document.addEventListener('visibilitychange', () => { if (document.hidden) lift(); });
window.addEventListener('pagehide', () => { release(); cleanup(); });
