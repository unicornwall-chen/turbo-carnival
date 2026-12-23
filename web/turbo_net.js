// 《渦輪嘉年華》網頁連線層：PeerJS（WebRTC 點對點）＋ jsQR 掃碼
// 由 NetworkManager.gd 在啟動時注入頁面，遊戲端用 pollEvents() 取回事件。
(() => {
  if (window.TurboNet) return;
  const PREFIX = 'turbo-carnival-v2-';
  const HB_MS = 2000, DEAD_MS = 9000, JOIN_MS = 15000;
  let peer = null, gen = 0, hosting = false, events = [], joinTimer = 0, hb = 0, lastTick = 0;
  const links = new Map(); // peerId -> {main, fast, seen}

  const push = (e) => {
    // 高頻狀態只保留每位玩家最新一筆，避免切到背景後塞爆
    if (e.event === 'fast') events = events.filter((o) => !(o.event === 'fast' && o.from === e.from));
    events.push(e);
  };
  const raw = (c, o) => { try { if (c && c.open) c.send(o); } catch (_) {} };

  function drop(id) {
    const l = links.get(id);
    if (!l) return;
    links.delete(id);
    try { l.main && l.main.close(); } catch (_) {}
    try { l.fast && l.fast.close(); } catch (_) {}
    push(hosting ? { event: 'peer_leave', peerId: id } : { event: 'host_lost' });
  }
  function wire(c, g) {
    const id = c.peer;
    const fast = c.label === 'fast';
    c.on('data', (d) => {
      if (g !== gen) return;
      const l = links.get(id);
      if (l) l.seen = Date.now();
      if (typeof d === 'string') push({ event: fast ? 'fast' : 'msg', from: id, data: d });
      else if (d && d.bye) drop(id);
    });
    c.on('close', () => { if (g === gen && !fast) drop(id); });
    c.on('error', () => {});
  }
  function heartbeat() {
    const now = Date.now();
    // 自己剛從背景醒來時，先給對方時間，不要立刻判定斷線
    const slept = now - lastTick > HB_MS * 2.2;
    lastTick = now;
    for (const [id, l] of [...links]) {
      if (slept) l.seen = now;
      raw(l.main, { hb: 1 });
      if (now - l.seen > DEAD_MS) drop(id);
    }
  }
  function reset() {
    gen++;
    clearTimeout(joinTimer); clearInterval(hb);
    for (const l of links.values()) raw(l.main, { bye: 1 });
    links.clear();
    events = [];
    const p = peer; peer = null;
    if (p) setTimeout(() => { try { p.destroy(); } catch (_) {} }, 250);
    lastTick = Date.now();
    hb = setInterval(heartbeat, HB_MS);
    return gen;
  }
  const mk = (id) => {
    const o = Object.assign({ debug: 0 }, window.TURBO_PEER_OPTS || {});
    return id ? new Peer(id, o) : new Peer(o);
  };
  function keepSignal(p, g) {
    p.on('disconnected', () => setTimeout(() => {
      if (g === gen && !p.destroyed && p.disconnected) { try { p.reconnect(); } catch (_) {} }
    }, 1500));
  }

  window.TurboNet = {
    hostRoom(code) {
      const g = reset();
      hosting = true;
      const p = peer = mk(PREFIX + code);
      p.on('open', () => { if (g === gen) push({ event: 'host_open' }); });
      p.on('connection', (c) => {
        if (g !== gen) { c.close(); return; }
        wire(c, g);
        c.on('open', () => {
          if (g !== gen) return;
          if (c.label === 'fast') { const l = links.get(c.peer); if (l) l.fast = c; return; }
          links.set(c.peer, { main: c, fast: null, seen: Date.now() });
          const m = c.metadata || {};
          push({ event: 'peer_join', peerId: c.peer, racer: String(m.racer || ''), ver: Number(m.ver || 0) });
        });
      });
      p.on('error', (e) => {
        if (g !== gen) return;
        if (e.type === 'unavailable-id') push({ event: 'host_taken' });
        else if (e.type !== 'peer-unavailable' && !links.size) push({ event: 'host_error', reason: e.type });
      });
      keepSignal(p, g);
    },
    joinRoom(code, racer, ver) {
      const g = reset();
      hosting = false;
      const target = PREFIX + code;
      const fail = (reason) => { if (g === gen && !links.size) { clearTimeout(joinTimer); push({ event: 'join_fail', reason }); } };
      joinTimer = setTimeout(() => fail('timeout'), JOIN_MS);
      const p = peer = mk();
      p.on('open', () => {
        if (g !== gen || links.size) return;
        const c = p.connect(target, { label: 'main', reliable: true, serialization: 'json', metadata: { racer, ver } });
        wire(c, g);
        c.on('open', () => {
          if (g !== gen) return;
          clearTimeout(joinTimer);
          const l = { main: c, fast: null, seen: Date.now() };
          links.set(target, l);
          push({ event: 'joined' });
          const f = p.connect(target, { label: 'fast', reliable: false, serialization: 'json' });
          wire(f, g);
          f.on('open', () => { l.fast = f; });
        });
      });
      p.on('error', (e) => fail(e.type));
      keepSignal(p, g);
    },
    // 可靠訊息：名單、開賽、道具、成績
    send(id, s) { const l = links.get(id); if (l) raw(l.main, s); },
    broadcast(s) { for (const l of links.values()) raw(l.main, s); },
    // 高頻位置：走不排隊的通道；網路塞住時直接略過這一筆
    fast(s) {
      for (const l of links.values()) {
        const c = l.fast && l.fast.open ? l.fast : l.main;
        const dc = c && c.dataChannel;
        if (dc && dc.bufferedAmount > 32768) continue;
        raw(c, s);
      }
    },
    kick(id) { const l = links.get(id); if (!l) return; links.delete(id); setTimeout(() => { try { l.main.close(); } catch (_) {} }, 600); },
    pollEvents() { if (!events.length) return ''; const s = JSON.stringify(events); events = []; return s; },
    leave() { reset(); clearInterval(hb); hosting = false; },
    isTouch() { return matchMedia('(pointer: coarse)').matches; },
    pageUrl() { return /^https?:$/.test(location.protocol) ? location.origin + location.pathname : ''; },
    roomParam() {
      const c = new URLSearchParams(location.search).get('room') || '';
      if (c) try { history.replaceState(null, '', location.pathname); } catch (_) {}
      return c;
    },
    // 手機瀏覽器點 Godot 輸入框不會跳鍵盤，改用網頁輸入框
    askCode() {
      const { box, close } = overlay();
      box.innerHTML = '<div style="font-size:22px;font-weight:700;margin-bottom:12px">輸入好友房號</div>' +
        '<input maxlength="6" autocapitalize="characters" autocomplete="off" spellcheck="false" placeholder="TCXXXX" style="font-size:30px;width:220px;text-align:center;letter-spacing:4px;padding:8px;border:3px solid #52c276;border-radius:12px;text-transform:uppercase">';
      const inp = box.querySelector('input');
      const ok = () => { const v = inp.value.trim().toUpperCase(); if (v) { push({ event: 'code', text: v }); close(); } };
      inp.addEventListener('keydown', (e) => { if (e.key === 'Enter') ok(); });
      row(box, [['取消', '#6b6480', close], ['加入', '#3d9ef0', ok]]);
      inp.focus();
    },
    async startQRScan() {
      const { box, close, onClose } = overlay();
      box.innerHTML = '<div style="font-size:18px;font-weight:700;margin-bottom:8px">對準好友螢幕上的 QR Code</div>' +
        '<video playsinline muted autoplay style="max-width:80vw;max-height:58vh;border-radius:12px;background:#000"></video>';
      row(box, [['取消', '#6b6480', close]]);
      const v = box.querySelector('video');
      let stream = null, alive = true;
      onClose(() => { alive = false; stream && stream.getTracks().forEach((t) => t.stop()); });
      try {
        stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false });
      } catch (_) {
        close(); push({ event: 'scan_error' }); return;
      }
      if (!alive) { stream.getTracks().forEach((t) => t.stop()); return; }
      v.srcObject = stream;
      const cv = document.createElement('canvas'), cx = cv.getContext('2d', { willReadFrequently: true });
      const tick = () => {
        if (!alive) return;
        if (v.videoWidth) {
          const k = Math.min(1, 640 / v.videoWidth);
          cv.width = v.videoWidth * k; cv.height = v.videoHeight * k;
          cx.drawImage(v, 0, 0, cv.width, cv.height);
          const im = cx.getImageData(0, 0, cv.width, cv.height);
          const r = window.jsQR(im.data, im.width, im.height, { inversionAttempts: 'dontInvert' });
          if (r && r.data) { push({ event: 'code', text: r.data }); close(); return; }
        }
        setTimeout(tick, 150);
      };
      tick();
    },
  };

  function overlay() {
    const o = document.createElement('div');
    o.style.cssText = 'position:fixed;inset:0;z-index:9999;background:rgba(20,14,30,.72);display:flex;align-items:center;justify-content:center;font-family:sans-serif';
    const box = document.createElement('div');
    box.style.cssText = 'background:#fdf8f0;color:#3a2a36;border-radius:20px;padding:18px 22px;text-align:center';
    o.appendChild(box); document.body.appendChild(o);
    // 不讓按鍵與觸控穿透到遊戲
    for (const t of ['keydown', 'keyup', 'keypress', 'touchstart', 'touchend', 'touchmove', 'mousedown', 'mouseup']) o.addEventListener(t, (e) => e.stopPropagation());
    let cb = null, done = false;
    const close = () => { if (done) return; done = true; o.remove(); cb && cb(); const c = document.querySelector('canvas'); c && c.focus(); };
    return { box, close, onClose: (f) => { cb = f; } };
  }
  function row(box, btns) {
    const r = document.createElement('div');
    r.style.cssText = 'margin-top:14px;display:flex;gap:12px;justify-content:center';
    for (const [t, c, f] of btns) {
      const b = document.createElement('button');
      b.textContent = t;
      b.style.cssText = `font-size:20px;font-weight:700;color:#fff;background:${c};border:0;border-radius:12px;padding:10px 26px`;
      b.onclick = f; r.appendChild(b);
    }
    box.appendChild(r);
  }
  window.addEventListener('pagehide', () => { for (const l of links.values()) raw(l.main, { bye: 1 }); });
})();
