// ============================================================================
// KRAEM ERP | NOTIFICACIONES, RECORDATORIOS 15 MIN Y TIMBRE DE VIDEOLLAMADA
// Se carga globalmente en el marco principal (top window) vía kraem_nav.js
// ============================================================================
(function (window) {
  if (window.KraemJuntasNotify) return;

  let audioCtx = null;
  let ringInterval = null;
  let ringTimeout = null;
  let globalCallChannel = null;
  let globalTaskChannel = null;
  let activeRingRoom = null;
  let pollerHandle = null;
  let taskPollerHandle = null;

  function getDb() {
    return window.getSupabaseClient ? window.getSupabaseClient() : (window.client || window.supabaseClient || null);
  }

  function getAuth() {
    const auth = window.KraemAuth || {};
    return {
      userId: auth.user?.id || null,
      email: String(auth.user?.email || auth.profile?.email || '').toLowerCase(),
      empId: auth.profile?.empleado_id || null,
      name: auth.profile?.full_name || auth.profile?.username || auth.user?.email || 'Usuario'
    };
  }

  function escHtml(s) {
    return String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }

  function ensureAudio() {
    const Ctx = window.AudioContext || window.webkitAudioContext;
    if (!Ctx) return null;
    if (!audioCtx) audioCtx = new Ctx();
    if (audioCtx.state === 'suspended') {
      audioCtx.resume().catch(() => {});
    }
    return audioCtx;
  }

  function beepNote(freq, startOffset, duration, gainPeak) {
    const ctx = ensureAudio();
    if (!ctx) return;
    try {
      const now = ctx.currentTime + startOffset;
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(freq, now);
      gain.gain.setValueAtTime(0.0001, now);
      gain.gain.exponentialRampToValueAtTime(gainPeak || 0.16, now + 0.02);
      gain.gain.exponentialRampToValueAtTime(0.0001, now + duration);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start(now);
      osc.stop(now + duration + 0.02);
    } catch (_) {}
  }

  function playChime() {
    beepNote(587.33, 0, 0.22, 0.18);     // D5
    beepNote(880.00, 0.18, 0.35, 0.18);  // A5
  }

  function playRingBurst() {
    beepNote(523.25, 0.00, 0.18, 0.16);
    beepNote(659.25, 0.15, 0.18, 0.16);
    beepNote(783.99, 0.30, 0.28, 0.18);
    beepNote(523.25, 0.72, 0.18, 0.16);
    beepNote(659.25, 0.87, 0.18, 0.16);
    beepNote(783.99, 1.02, 0.28, 0.18);
  }

  function playRingtone() {
    stopRingtone();
    playRingBurst();
    ringInterval = setInterval(playRingBurst, 2600);
    ringTimeout = setTimeout(stopRingtone, 35000);
  }

  function stopRingtone() {
    if (ringInterval) { clearInterval(ringInterval); ringInterval = null; }
    if (ringTimeout) { clearTimeout(ringTimeout); ringTimeout = null; }
  }

  async function requestPermission() {
    ensureAudio();
    if (!('Notification' in window)) return 'unsupported';
    if (Notification.permission === 'granted') return 'granted';
    if (Notification.permission === 'denied') return 'denied';
    try {
      return await Notification.requestPermission();
    } catch (_) {
      return Notification.permission;
    }
  }

  function showOsNotification(title, body, url) {
    if (!('Notification' in window) || Notification.permission !== 'granted') return;
    const opts = {
      body: body || '',
      icon: 'icon-192.png',
      badge: 'icon-192.png',
      vibrate: [220, 100, 220],
      tag: 'kraem-junta-' + Date.now(),
      data: { url: url || 'juntas_calendario.html' }
    };
    if (navigator.serviceWorker && navigator.serviceWorker.ready) {
      navigator.serviceWorker.ready.then(reg => {
        if (reg && reg.showNotification) reg.showNotification(title, opts);
        else new Notification(title, opts);
      }).catch(() => {
        try { new Notification(title, opts); } catch (_) {}
      });
    } else {
      try { new Notification(title, opts); } catch (_) {}
    }
  }

  function openRoomTarget(url) {
    stopRingtone();
    dismissCallBanner();
    dismissReminderBanner();
    if (window.self === window.top && typeof window.openModuleInShell === 'function' && window.innerWidth > 1024) {
      window.openModuleInShell(url, 'Calendario, Juntas & Video');
    } else if (window.self !== window.top && window.parent && typeof window.parent.openModuleInShell === 'function') {
      window.parent.openModuleInShell(url, 'Calendario, Juntas & Video');
    } else {
      window.location.href = url;
    }
  }

  function ensureToastContainer() {
    let box = document.getElementById('kraemNotifyHost');
    if (box) return box;
    box = document.createElement('div');
    box.id = 'kraemNotifyHost';
    box.style.cssText = 'position:fixed;right:16px;bottom:16px;z-index:9999;display:flex;flex-direction:column;gap:10px;max-width:360px;width:calc(100vw - 32px);pointer-events:none;';
    document.body.appendChild(box);
    return box;
  }

  function dismissReminderBanner() {
    const el = document.getElementById('kraemRemToast');
    if (el) el.remove();
  }

  function dismissCallBanner() {
    activeRingRoom = null;
    const el = document.getElementById('kraemIncomingCall');
    if (el) el.remove();
  }

  function showReminderBanner(junta, minsLabel) {
    dismissReminderBanner();
    const host = ensureToastContainer();
    const el = document.createElement('div');
    el.id = 'kraemRemToast';
    el.style.cssText = 'pointer-events:auto;background:#0f172a;color:#f8fafc;border:1px solid rgba(59,130,246,0.5);border-left:5px solid #3b82f6;border-radius:12px;padding:12px 14px;box-shadow:0 12px 30px rgba(0,0,0,0.4);font-family:-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif;';
    const url = `juntas_calendario.html?tab=sala&room=${encodeURIComponent(junta.sala_codigo)}`;
    el.innerHTML = `
      <div style="display:flex;justify-content:space-between;align-items:flex-start;gap:8px;">
        <div style="font-size:12px;font-weight:800;color:#60a5fa;"><i class="fas fa-bell"></i> ${escHtml(minsLabel)}</div>
        <button type="button" id="krRemClose" style="border:none;background:transparent;color:#94a3b8;cursor:pointer;font-size:13px;">✕</button>
      </div>
      <div style="font-size:13px;font-weight:800;margin:4px 0 2px;">${escHtml(junta.titulo)}</div>
      <div style="font-size:11px;color:#94a3b8;margin-bottom:9px;">${escHtml(String(junta.hora_inicio || '').slice(0, 5))} · Sala ${escHtml(junta.sala_codigo)}</div>
      <div style="display:flex;gap:7px;">
        <button type="button" id="krRemJoin" style="flex:1;border:none;background:#0ea5e9;color:#fff;border-radius:7px;padding:7px 10px;font-size:12px;font-weight:800;cursor:pointer;">🎥 Unirme a Sala</button>
        <button type="button" id="krRemLater" style="border:1px solid rgba(255,255,255,0.18);background:transparent;color:#cbd5e1;border-radius:7px;padding:7px 10px;font-size:11.5px;font-weight:700;cursor:pointer;">Luego</button>
      </div>
    `;
    host.appendChild(el);
    el.querySelector('#krRemClose').onclick = dismissReminderBanner;
    el.querySelector('#krRemLater').onclick = dismissReminderBanner;
    el.querySelector('#krRemJoin').onclick = () => openRoomTarget(url);
  }

  function showIncomingCallPopup(payload) {
    dismissCallBanner();
    activeRingRoom = payload.roomCode;
    const host = ensureToastContainer();
    const el = document.createElement('div');
    el.id = 'kraemIncomingCall';
    el.style.cssText = 'pointer-events:auto;background:#090d16;color:#f8fafc;border:1px solid rgba(16,185,129,0.65);border-left:5px solid #10b981;border-radius:14px;padding:14px;box-shadow:0 16px 40px rgba(0,0,0,0.55);font-family:-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif;';
    const url = `juntas_calendario.html?tab=sala&room=${encodeURIComponent(payload.roomCode)}`;
    el.innerHTML = `
      <div style="font-size:11px;font-weight:800;color:#34d399;text-transform:uppercase;letter-spacing:0.5px;">📞 Llamada Entrante KRAEM</div>
      <div style="font-size:14px;font-weight:900;margin:4px 0 2px;">${escHtml(payload.title || 'Sala de Videoconferencia')}</div>
      <div style="font-size:11.5px;color:#cbd5e1;margin-bottom:10px;">Te está llamando: <b>${escHtml(payload.fromName || 'Equipo')}</b> · Sala ${escHtml(payload.roomCode)}</div>
      <div style="display:flex;gap:8px;">
        <button type="button" id="krCallAnswer" style="flex:1;border:none;background:#10b981;color:#fff;border-radius:8px;padding:8px 12px;font-size:12.5px;font-weight:800;cursor:pointer;">🎥 Contestar</button>
        <button type="button" id="krCallDecline" style="border:none;background:#e11d48;color:#fff;border-radius:8px;padding:8px 12px;font-size:12px;font-weight:800;cursor:pointer;">✖ Rechazar</button>
      </div>
    `;
    host.appendChild(el);
    el.querySelector('#krCallAnswer').onclick = () => openRoomTarget(url);
    el.querySelector('#krCallDecline').onclick = () => {
      stopRingtone();
      dismissCallBanner();
    };
  }

  function isUserInvited(junta, auth) {
    if (auth.userId && junta.organizador_user_id === auth.userId) return true;
    if (auth.email && junta.organizador_email && junta.organizador_email.toLowerCase() === auth.email) return true;
    const parts = Array.isArray(junta.participantes) ? junta.participantes : [];
    if (!parts.length) return true; // Juntas abiertas de planta si no listaron específicos
    return parts.some(p => {
      if (auth.userId && p.user_id && p.user_id === auth.userId) return true;
      if (auth.empId && p.empleado_id && String(p.empleado_id) === String(auth.empId)) return true;
      if (auth.email && p.email && String(p.email).toLowerCase() === auth.email) return true;
      return false;
    });
  }

  async function checkUpcomingMeetings() {
    const db = getDb();
    if (!db) return;
    const auth = getAuth();
    if (!auth.userId && !auth.email) return;

    const now = new Date();
    const today = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
    try {
      const { data, error } = await db
        .from('erp_juntas')
        .select('id, titulo, fecha, hora_inicio, hora_fin, sala_codigo, organizador_user_id, organizador_email, participantes, estatus')
        .eq('fecha', today)
        .in('estatus', ['PROGRAMADA', 'EN_CURSO']);
      if (error || !Array.isArray(data)) return;

      data.forEach(j => {
        if (!isUserInvited(j, auth)) return;
        const startDt = new Date(`${j.fecha}T${String(j.hora_inicio || '00:00').slice(0, 5)}:00`);
        const minsLeft = (startDt - now) / 60000;
        const url = `juntas_calendario.html?tab=sala&room=${encodeURIComponent(j.sala_codigo)}`;

        if (minsLeft <= 15 && minsLeft > 2) {
          const k15 = `kraem_rem_15m_${j.id}_${j.fecha}`;
          if (!localStorage.getItem(k15)) {
            localStorage.setItem(k15, '1');
            playChime();
            showOsNotification(`⏰ Junta en ${Math.max(1, Math.round(minsLeft))} min: ${j.titulo}`, `Inicia ${String(j.hora_inicio || '').slice(0, 5)} · Sala ${j.sala_codigo}`, url);
            showReminderBanner(j, `Recordatorio: inicia en ${Math.max(1, Math.round(minsLeft))} min`);
          }
        } else if (minsLeft <= 2 && minsLeft >= -3) {
          const kNow = `kraem_rem_now_${j.id}_${j.fecha}`;
          if (!localStorage.getItem(kNow)) {
            localStorage.setItem(kNow, '1');
            playChime();
            showOsNotification(`🎥 Tu junta inicia ahora: ${j.titulo}`, `Sala ${j.sala_codigo} lista para entrar`, url);
            showReminderBanner(j, '¡Tu junta inicia ahora!');
          }
        }
      });
    } catch (_) {}
  }

  function isRingTargetForMe(payload, auth) {
    if (!payload) return false;
    if (auth.userId && payload.fromUserId && payload.fromUserId === auth.userId) return false;
    if (auth.email && payload.fromEmail && payload.fromEmail.toLowerCase() === auth.email) return false;
    // Evitar timbrar si ya está en esa misma sala
    if (window.location.search && window.location.search.toUpperCase().includes(String(payload.roomCode || '').toUpperCase())) {
      return false;
    }
    const frames = document.querySelectorAll('#appWorkspaceFrame, .sap-tab-frame');
    for (const fr of frames) {
      if (fr && fr.src && fr.src.toUpperCase().includes(String(payload.roomCode || '').toUpperCase())) return false;
    }
    if (!payload.targets || payload.targets === 'ALL') return true;
    const arr = Array.isArray(payload.targets) ? payload.targets : [];
    return arr.some(t => {
      if (auth.userId && t.user_id && t.user_id === auth.userId) return true;
      if (auth.empId && t.empleado_id && String(t.empleado_id) === String(auth.empId)) return true;
      if (auth.email && t.email && String(t.email).toLowerCase() === auth.email) return true;
      return false;
    });
  }

  function ensureGlobalCallChannel(subscribeListener) {
    const db = getDb();
    if (!db) return null;
    if (globalCallChannel) return globalCallChannel;

    const ch = db.channel('kraem-global-calls', { config: { broadcast: { self: false } } });
    if (subscribeListener) {
      ch.on('broadcast', { event: 'call' }, ({ payload }) => {
        if (!payload) return;
        const auth = getAuth();
        if (payload.type === 'ring' && isRingTargetForMe(payload, auth)) {
          playRingtone();
          const url = `juntas_calendario.html?tab=sala&room=${encodeURIComponent(payload.roomCode)}`;
          showOsNotification(`📞 Llamada entrante: ${payload.title || 'Junta KRAEM'}`, `${payload.fromName || 'Equipo'} te está llamando`, url);
          showIncomingCallPopup(payload);
        } else if (payload.type === 'ring-cancel' && activeRingRoom && payload.roomCode === activeRingRoom) {
          stopRingtone();
          dismissCallBanner();
        }
      });
    }
    ch.subscribe();
    globalCallChannel = ch;
    return ch;
  }

  async function ringUsers({ roomCode, title, juntaId, targets }) {
    const auth = getAuth();
    const ch = ensureGlobalCallChannel(window.self === window.top);
    if (!ch) return false;
    await ch.send({
      type: 'broadcast',
      event: 'call',
      payload: {
        type: 'ring',
        roomCode,
        title: title || `Sala ${roomCode}`,
        juntaId: juntaId || null,
        targets: targets || 'ALL',
        fromName: auth.name,
        fromUserId: auth.userId,
        fromEmail: auth.email
      }
    });
    return true;
  }

  async function cancelRing(roomCode) {
    const ch = ensureGlobalCallChannel(window.self === window.top);
    if (!ch) return;
    await ch.send({
      type: 'broadcast',
      event: 'call',
      payload: { type: 'ring-cancel', roomCode }
    });
  }

  /* --- NOTIFICACIONES EN TIEMPO REAL DE TAREAS Y VALIDACIONES --- */
  function matchesPerson(uid, empId, email, auth) {
    if (uid && auth.userId && String(uid) === String(auth.userId)) return true;
    if (empId && auth.empId && String(empId) === String(auth.empId)) return true;
    if (email && auth.email && String(email).toLowerCase() === auth.email) return true;
    return false;
  }

  function isQualityOrHighRank() {
    const k = window.KraemAuth;
    if (!k) return false;
    if (typeof k.isHighRank === 'function' && k.isHighRank()) return true;
    return typeof k.canEdit === 'function' && k.canEdit('calidad');
  }

  function showTaskAlertBanner(title, sub, url, accentColor, btnLabel) {
    const old = document.getElementById('kraemTaskAlertToast');
    if (old) old.remove();
    const host = ensureToastContainer();
    const el = document.createElement('div');
    el.id = 'kraemTaskAlertToast';
    el.style.cssText = `pointer-events:auto;background:#0f172a;color:#f8fafc;border:1px solid ${accentColor};border-left:5px solid ${accentColor};border-radius:12px;padding:12px 14px;box-shadow:0 12px 30px rgba(0,0,0,0.42);font-family:-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif;`;
    el.innerHTML = `
      <div style="display:flex;justify-content:space-between;align-items:flex-start;gap:8px;">
        <div style="font-size:12px;font-weight:800;color:${accentColor};">${escHtml(title)}</div>
        <button type="button" id="krTaskClose" style="border:none;background:transparent;color:#94a3b8;cursor:pointer;font-size:13px;">✕</button>
      </div>
      <div style="font-size:12px;color:#e2e8f0;margin:4px 0 9px;">${escHtml(sub)}</div>
      <div style="display:flex;gap:7px;">
        <button type="button" id="krTaskOpen" style="flex:1;border:none;background:${accentColor};color:#fff;border-radius:7px;padding:7px 10px;font-size:12px;font-weight:800;cursor:pointer;">${escHtml(btnLabel || 'Abrir Mis Tareas')}</button>
        <button type="button" id="krTaskDismiss" style="border:1px solid rgba(255,255,255,0.18);background:transparent;color:#cbd5e1;border-radius:7px;padding:7px 10px;font-size:11.5px;font-weight:700;cursor:pointer;">Cerrar</button>
      </div>
    `;
    host.appendChild(el);
    el.querySelector('#krTaskClose').onclick = () => el.remove();
    el.querySelector('#krTaskDismiss').onclick = () => el.remove();
    el.querySelector('#krTaskOpen').onclick = () => { el.remove(); openRoomTarget(url); };
    setTimeout(() => { if (el.parentNode) el.remove(); }, 18000);
  }

  function refreshAllTaskCountersAndFrames(detail) {
    if (typeof window.cargarContadorMisTareas === 'function') {
      window.cargarContadorMisTareas();
    }
    window.dispatchEvent(new CustomEvent('kraem:tasks-changed', { detail: detail || {} }));
    document.querySelectorAll('#appWorkspaceFrame, .sap-tab-frame').forEach(fr => {
      try {
        if (fr && fr.contentWindow) fr.contentWindow.postMessage({ type: 'KRAEM_TASKS_UPDATED', detail: detail || {} }, '*');
      } catch (_) {}
    });
  }

  function handleIncomingTaskEvent(payload) {
    if (!payload) return;
    const auth = getAuth();
    const isSender = (auth.userId && payload.byUserId && payload.byUserId === auth.userId)
      || (auth.email && payload.byEmail && payload.byEmail.toLowerCase() === auth.email);

    if (!isSender) {
      const forAssignee = matchesPerson(payload.asignado_user_id, payload.asignado_empleado_id, payload.asignado_email, auth);
      const forAssigner = matchesPerson(payload.asignado_por_user_id, null, payload.asignado_por_email, auth);

      if (payload.type === 'task-assigned' && forAssignee) {
        playChime();
        showOsNotification(`📋 Nueva tarea asignada: ${payload.folio || ''}`, `${payload.byName || 'Equipo'} te asignó: ${payload.titulo || ''}`, 'mis_tareas.html');
        showTaskAlertBanner(`📋 Nueva Tarea Asignada (${payload.folio || 'Nueva'})`, `${payload.byName || 'Equipo'} te asignó: ${payload.titulo || ''}`, 'mis_tareas.html', '#f59e0b', 'Abrir Mis Tareas');
      } else if (payload.type === 'task-submitted' && (forAssigner || isQualityOrHighRank())) {
        playChime();
        showOsNotification(`✅ Tarea concluida por validar (${payload.folio || ''})`, `${payload.byName || payload.asignado_nombre || 'Responsable'} concluyó: ${payload.titulo || ''}`, 'mis_tareas.html?tab=planta');
        showTaskAlertBanner(`✅ Tarea Lista para Validar (${payload.folio || ''})`, `${payload.byName || payload.asignado_nombre || 'Responsable'} concluyó "${payload.titulo || ''}". Revísala para aprobar o regresar.`, 'mis_tareas.html?tab=planta', '#10b981', '🔍 Revisar y Validar');
      } else if (payload.type === 'task-validated' && forAssignee) {
        const ok = payload.estatus === 'COMPLETADA';
        playChime();
        showOsNotification(ok ? `✔ Tarea aprobada (${payload.folio || ''})` : `↩ Tarea devuelta (${payload.folio || ''})`, payload.titulo || '', 'mis_tareas.html');
        showTaskAlertBanner(ok ? `✔ Tarea Aprobada (${payload.folio || ''})` : `↩ Tarea Devuelta para Corrección (${payload.folio || ''})`, payload.titulo || '', 'mis_tareas.html', ok ? '#10b981' : '#f43f5e', 'Ver Detalle');
      }
    }
    refreshAllTaskCountersAndFrames(payload);
  }

  function ensureGlobalTaskChannel(subscribeListener) {
    const db = getDb();
    if (!db) return null;
    if (globalTaskChannel) return globalTaskChannel;

    const ch = db.channel('kraem-global-tasks', { config: { broadcast: { self: false } } });
    if (subscribeListener) {
      ch.on('broadcast', { event: 'task' }, ({ payload }) => handleIncomingTaskEvent(payload));
      ch.on('postgres_changes', { event: '*', schema: 'public', table: 'erp_tareas' }, (pgEvt) => {
        refreshAllTaskCountersAndFrames({ type: 'pg', row: pgEvt.new || pgEvt.old });
      });
    }
    ch.subscribe();
    globalTaskChannel = ch;
    return ch;
  }

  async function emitTaskEvent(evt) {
    const auth = getAuth();
    const payload = {
      ...(evt || {}),
      byName: auth.name,
      byUserId: auth.userId,
      byEmail: auth.email,
      ts: Date.now()
    };
    const ch = ensureGlobalTaskChannel(window.self === window.top);
    if (ch) {
      ch.send({ type: 'broadcast', event: 'task', payload }).catch(() => {});
    }
    refreshAllTaskCountersAndFrames(payload);
    if (window.self !== window.top && window.parent) {
      try { window.parent.postMessage({ type: 'KRAEM_TASKS_UPDATED', detail: payload }, '*'); } catch (_) {}
    }
    return true;
  }

  function startGlobalWatcher() {
    if (window.self !== window.top) return; // Solo el marco principal vigila alertas para evitar duplicados
    const path = (window.location.pathname || '').toLowerCase();
    if (path.endsWith('/index.html') || path.endsWith('/')) return;

    const boot = () => {
      ensureGlobalCallChannel(true);
      ensureGlobalTaskChannel(true);
      checkUpcomingMeetings();
      if (!pollerHandle) {
        pollerHandle = setInterval(checkUpcomingMeetings, 30000);
      }
      if (!taskPollerHandle) {
        taskPollerHandle = setInterval(() => {
          if (typeof window.cargarContadorMisTareas === 'function') window.cargarContadorMisTareas();
          if (typeof window.cargarContadorJuntasHoy === 'function') window.cargarContadorJuntasHoy();
        }, 25000);
      }
    };
    if (window.KraemAuth && window.KraemAuth.ready) boot();
    else document.addEventListener('kraem:authready', boot, { once: true });
  }

  // Desbloquea AudioContext al primer clic del usuario
  document.addEventListener('click', () => { if (audioCtx && audioCtx.state === 'suspended') audioCtx.resume().catch(() => {}); }, { passive: true });

  window.KraemJuntasNotify = {
    requestPermission,
    playChime,
    playRingtone,
    stopRingtone,
    ringUsers,
    cancelRing,
    emitTaskEvent,
    checkUpcomingMeetings
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', startGlobalWatcher);
  } else {
    startGlobalWatcher();
  }
})(window);
