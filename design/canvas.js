(() => {
  const { IOS_ARTBOARDS, IPAD_ARTBOARDS, FEED_ITEMS } = window.ZhiDesignKit;
  const ALL_BOARDS = [...IOS_ARTBOARDS, ...IPAD_ARTBOARDS];

  const state = {
    scale: 0.45,
    tx: 40,
    ty: 40,
    appearance: 'light',
    lightReaderTheme: 'white',
    darkReaderTheme: 'black',
    redlines: false,
    selectedId: 'ipad-hero',
    hero: {
      channel: 'recommend',
      itemId: 'ans-1',
      stage: 'browse', // 'browse' | 'comments' | 'focus'
      showAa: false,
      fontSize: 17,
      widthMode: 'standard'
    }
  };

  const els = {
    viewport: document.getElementById('canvasViewport'),
    world: document.getElementById('canvasWorld'),
    nav: document.getElementById('artboardNav'),
    count: document.getElementById('artboardCount'),
    inspector: document.getElementById('inspectorBody'),
    inspectorBadge: document.getElementById('inspectorBadge'),
    zoomReadout: document.getElementById('zoomReset'),
    leftPanel: document.getElementById('leftPanel'),
    rightPanel: document.getElementById('rightPanel'),
    toggleLeft: document.getElementById('toggleLeft'),
    toggleRight: document.getElementById('toggleRight'),
    toggleRedlines: document.getElementById('toggleRedlines')
  };

  // Layout coordinates for all 4 sections on the infinite canvas
  function computeLayout() {
    const sections = [];
    const placements = new Map();
    const x0 = 80;
    let y = 130;

    // Section 1: iOS baseline (4 phone screens horizontally)
    const sec1Boards = ALL_BOARDS.filter((b) => b.section.startsWith('01'));
    sections.push({ title: sec1Boards[0].section, x: x0, y: y - 96 });
    let x = x0;
    sec1Boards.forEach((b) => {
      placements.set(b.id, { x, y });
      x += b.width + 90;
    });
    y += 852 + 220;

    // Section 2: iPadOS Landscape (9 screens in 3x3 grid)
    const sec2Boards = ALL_BOARDS.filter((b) => b.section.startsWith('02'));
    sections.push({ title: sec2Boards[0].section, x: x0, y: y - 96 });
    sec2Boards.forEach((b, idx) => {
      const col = idx % 3;
      const row = Math.floor(idx / 3);
      placements.set(b.id, {
        x: x0 + col * (1158 + 110),
        y: y + row * (756 + 120)
      });
    });
    const sec2Rows = Math.ceil(sec2Boards.length / 3);
    y += sec2Rows * (756 + 120) + 140;

    // Section 3: iPadOS Portrait & Split View
    const sec3Boards = ALL_BOARDS.filter((b) => b.section.startsWith('03'));
    sections.push({ title: sec3Boards[0].section, x: x0, y: y - 96 });
    x = x0;
    let maxH3 = 0;
    sec3Boards.forEach((b) => {
      placements.set(b.id, { x, y });
      x += b.width + 110;
      if (b.height > maxH3) maxH3 = b.height;
    });
    y += maxH3 + 220;

    // Section 4: Design System Board
    const sec4Boards = ALL_BOARDS.filter((b) => b.section.startsWith('04'));
    sections.push({ title: sec4Boards[0].section, x: x0, y: y - 96 });
    sec4Boards.forEach((b) => {
      placements.set(b.id, { x: x0, y });
    });

    return { sections, placements };
  }

  const layout = computeLayout();

  function buildRedlineLayer(board) {
    let redlines = board.redlines;
    if (board.isInteractiveHero) {
      if (state.hero.stage === 'comments') {
        redlines = [
          { type: 'v', x: 80, label: 'Rail 80pt', lx: 8, ly: 66 },
          { type: 'v', x: 758, label: '正文 678pt（行宽 580pt）', lx: 350, ly: 66 },
          { type: 'tag', text: '评论侧栏 400pt', lx: 910, ly: 66 }
        ];
      } else if (state.hero.stage === 'focus') {
        redlines = [
          { type: 'v', x: 259, label: '左留白 259pt', lx: 110, ly: 96 },
          { type: 'v', x: 899, label: '黄金阅读行宽 640pt', lx: 520, ly: 96 }
        ];
      }
    }
    if (!redlines || !redlines.length) return '';
    const items = redlines.map((r) => {
      if (r.type === 'v') {
        return `<div class="rl-guide" style="left:${r.x}px"></div><div class="rl-tag" style="left:${r.lx}px;top:${r.ly}px">${r.label}</div>`;
      }
      if (r.type === 'h') {
        return `<div class="rl-guide-h" style="top:${r.y}px"></div><div class="rl-tag" style="left:${r.lx}px;top:${r.ly}px">${r.label}</div>`;
      }
      return `<div class="rl-tag" style="left:${r.lx}px;top:${r.ly}px">${r.text}</div>`;
    }).join('');
    return `<div class="redline-layer">${items}</div>`;
  }

  function renderCanvas() {
    els.world.innerHTML = '';

    layout.sections.forEach((sec) => {
      const banner = document.createElement('div');
      banner.className = 'canvas-section-banner';
      banner.style.left = `${sec.x}px`;
      banner.style.top = `${sec.y}px`;
      const parts = sec.title.split(' · ');
      banner.innerHTML = `<span>${parts[0]}</span><strong>${parts[1] || ''}</strong>${parts[2] ? `<em>${parts[2]}</em>` : ''}`;
      els.world.appendChild(banner);
    });

    ALL_BOARDS.forEach((board) => {
      const pos = layout.placements.get(board.id);
      const wrap = document.createElement('section');
      wrap.className = `artboard-wrap ${state.selectedId === board.id ? 'is-selected' : ''}`;
      wrap.dataset.boardId = board.id;
      wrap.style.left = `${pos.x}px`;
      wrap.style.top = `${pos.y}px`;
      wrap.style.width = `${board.width}px`;

      const html = board.isInteractiveHero ? board.render(state.hero) : board.render();
      wrap.innerHTML = `
        <div class="artboard-meta" data-select-board="${board.id}">
          <span>${board.title}</span>
          <span class="artboard-meta-dim">${board.width} × ${board.height} pt</span>
        </div>
        <div class="artboard-frame ${board.deviceClass}" style="width:${board.width}px;height:${board.height}px">
          ${html}
          ${buildRedlineLayer(board)}
        </div>
      `;
      els.world.appendChild(wrap);
    });

    syncThemeChipsInPopovers();
    renderNav();
    renderInspector();
  }

  function refreshHeroOnly() {
    const heroBoard = ALL_BOARDS.find((b) => b.id === 'ipad-hero');
    const wrap = els.world.querySelector('[data-board-id="ipad-hero"] .artboard-frame');
    if (!heroBoard || !wrap) return;
    wrap.innerHTML = `${heroBoard.render(state.hero)}${buildRedlineLayer(heroBoard)}`;
    syncThemeChipsInPopovers();
  }

  function syncThemeChipsInPopovers() {
    const activeTheme = currentReaderTheme();
    document.querySelectorAll('[data-pop-theme]').forEach((btn) => {
      const allowed = !btn.dataset.mode || btn.dataset.mode === state.appearance;
      btn.classList.toggle('is-hidden', !allowed);
      btn.classList.toggle('is-selected', btn.dataset.popTheme === activeTheme);
    });
  }

  function renderNav() {
    const groups = new Map();
    ALL_BOARDS.forEach((b) => {
      if (!groups.has(b.section)) groups.set(b.section, []);
      groups.get(b.section).push(b);
    });
    els.count.textContent = ALL_BOARDS.length;
    els.nav.innerHTML = Array.from(groups.entries()).map(([sec, boards]) => `
      <div class="nav-section">
        <div class="nav-section-head"><span>${sec.split('（')[0]}</span><span>${boards.length}</span></div>
        ${boards.map((b) => `
          <button type="button" class="nav-item ${state.selectedId === b.id ? 'is-selected' : ''}" data-nav-board="${b.id}">
            <span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${b.title}</span>
            <span class="nav-item-dim">${b.width}×${b.height}</span>
          </button>
        `).join('')}
      </div>
    `).join('');
  }

  function renderInspector() {
    const b = ALL_BOARDS.find((x) => x.id === state.selectedId) || ALL_BOARDS[0];
    els.inspectorBadge.textContent = `${b.width}×${b.height}`;
    els.inspector.innerHTML = `
      <div class="ins-block">
        <div class="ins-kicker">当前选中画板</div>
        <h3 class="ins-title">${b.title}</h3>
        <p class="ins-desc">${b.spec.device}</p>
        <div class="ins-kv-grid">
          <div class="ins-kv"><label>逻辑尺寸 (pt)</label><strong>${b.width} × ${b.height} pt</strong></div>
          <div class="ins-kv"><label>物理像素 (@2x)</label><strong>${b.width * 2} × ${b.height * 2} px</strong></div>
          <div class="ins-kv" style="grid-column:1 / -1"><label>断点与栏位</label><strong>${b.spec.breakpoint} · ${b.spec.columns}</strong></div>
        </div>
      </div>
      <div class="ins-block">
        <div class="ins-kicker">iPadOS 设计意图与交互</div>
        <ul class="ins-list">
          ${b.spec.notes.map((n) => `<li>${n}</li>`).join('')}
        </ul>
      </div>
      <div class="ins-block">
        <div class="ins-kicker">对应代码模块 / Tokens</div>
        <div class="ins-pill-row">
          ${b.spec.tokens.map((t) => `<span class="ins-pill">${t}</span>`).join('')}
        </div>
      </div>
    `;
  }

  function selectBoard(id, shouldFocus = false) {
    state.selectedId = id;
    document.querySelectorAll('.artboard-wrap').forEach((w) => {
      w.classList.toggle('is-selected', w.dataset.boardId === id);
    });
    document.querySelectorAll('.nav-item').forEach((n) => {
      n.classList.toggle('is-selected', n.dataset.navBoard === id);
    });
    renderInspector();
    if (shouldFocus) focusBoard(id);
  }

  function applyTransform() {
    els.world.style.transform = `translate3d(${state.tx}px, ${state.ty}px, 0) scale(${state.scale})`;
    els.zoomReadout.textContent = `${Math.round(state.scale * 100)}%`;
  }

  function clampScale(s) {
    return Math.min(1.6, Math.max(0.12, s));
  }

  function zoomAt(nextScale, cx, cy) {
    const prev = state.scale;
    const clamped = clampScale(nextScale);
    const rect = els.viewport.getBoundingClientRect();
    const vx = cx !== undefined ? cx - rect.left : rect.width / 2;
    const vy = cy !== undefined ? cy - rect.top : rect.height / 2;
    state.tx = vx - (vx - state.tx) * (clamped / prev);
    state.ty = vy - (vy - state.ty) * (clamped / prev);
    state.scale = clamped;
    applyTransform();
  }

  function focusBoard(id) {
    const b = ALL_BOARDS.find((x) => x.id === id);
    const pos = layout.placements.get(id);
    if (!b || !pos) return;
    const rect = els.viewport.getBoundingClientRect();
    const pad = 72;
    const scaleX = (rect.width - pad * 2) / b.width;
    const scaleY = (rect.height - pad * 2) / b.height;
    state.scale = clampScale(Math.min(scaleX, scaleY, 1.0));
    state.tx = rect.width / 2 - (pos.x + b.width / 2) * state.scale;
    state.ty = rect.height / 2 - (pos.y + b.height / 2) * state.scale;
    applyTransform();
  }

  function fitAll() {
    let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
    ALL_BOARDS.forEach((b) => {
      const p = layout.placements.get(b.id);
      minX = Math.min(minX, p.x);
      minY = Math.min(minY, p.y - 110);
      maxX = Math.max(maxX, p.x + b.width);
      maxY = Math.max(maxY, p.y + b.height);
    });
    const rect = els.viewport.getBoundingClientRect();
    const pad = 48;
    const w = maxX - minX;
    const h = maxY - minY;
    state.scale = clampScale(Math.min((rect.width - pad * 2) / w, (rect.height - pad * 2) / h));
    state.tx = rect.width / 2 - (minX + w / 2) * state.scale;
    state.ty = rect.height / 2 - (minY + h / 2) * state.scale;
    applyTransform();
  }

  function currentReaderTheme() {
    return state.appearance === 'dark' ? state.darkReaderTheme : state.lightReaderTheme;
  }

  function syncAppearanceAndTheme() {
    document.body.dataset.appearance = state.appearance;
    const activeTheme = currentReaderTheme();
    document.body.dataset.readerTheme = activeTheme;

    document.querySelectorAll('[data-set-appearance]').forEach((btn) => {
      btn.classList.toggle('is-active', btn.dataset.setAppearance === state.appearance);
    });
    document.querySelectorAll('[data-set-reader-theme]').forEach((btn) => {
      const allowed = btn.dataset.mode === state.appearance;
      btn.classList.toggle('is-hidden', !allowed);
      btn.classList.toggle('is-active', btn.dataset.setReaderTheme === activeTheme);
    });
    syncThemeChipsInPopovers();
  }

  // Panning & Wheel Zoom
  let panning = false;
  let panStart = { x: 0, y: 0, tx: 0, ty: 0 };

  els.viewport.addEventListener('pointerdown', (e) => {
    if (e.target.closest('[data-stop-pan="true"], [data-interactive="card"], [data-action], [data-pop-theme]')) {
      return;
    }
    const meta = e.target.closest('[data-select-board]');
    if (meta) {
      selectBoard(meta.dataset.selectBoard, false);
    }
    panning = true;
    panStart = { x: e.clientX, y: e.clientY, tx: state.tx, ty: state.ty };
    els.viewport.classList.add('is-panning');
    els.viewport.setPointerCapture(e.pointerId);
  });

  els.viewport.addEventListener('pointermove', (e) => {
    if (!panning) return;
    state.tx = panStart.tx + (e.clientX - panStart.x);
    state.ty = panStart.ty + (e.clientY - panStart.y);
    applyTransform();
  });

  const endPan = () => {
    panning = false;
    els.viewport.classList.remove('is-panning');
  };
  els.viewport.addEventListener('pointerup', endPan);
  els.viewport.addEventListener('pointercancel', endPan);

  els.viewport.addEventListener('dblclick', (e) => {
    const wrap = e.target.closest('.artboard-wrap');
    if (wrap && !e.target.closest('[data-action], [data-interactive="card"], [data-pop-theme]')) {
      selectBoard(wrap.dataset.boardId, true);
    }
  });

  els.viewport.addEventListener('wheel', (e) => {
    e.preventDefault();
    if (e.ctrlKey || e.metaKey) {
      const factor = Math.exp(-e.deltaY * 0.004);
      zoomAt(state.scale * factor, e.clientX, e.clientY);
    } else {
      state.tx -= e.deltaX;
      state.ty -= e.deltaY;
      applyTransform();
    }
  }, { passive: false });

  // Interactive handlers inside Hero Artboard & Panels
  document.addEventListener('click', (e) => {
    const navBtn = e.target.closest('[data-nav-board]');
    if (navBtn) {
      selectBoard(navBtn.dataset.navBoard, true);
      return;
    }

    const appBtn = e.target.closest('[data-set-appearance]');
    if (appBtn) {
      state.appearance = appBtn.dataset.setAppearance;
      syncAppearanceAndTheme();
      return;
    }

    const rtBtn = e.target.closest('[data-set-reader-theme]');
    if (rtBtn) {
      const t = rtBtn.dataset.setReaderTheme;
      if (state.appearance === 'dark') state.darkReaderTheme = t;
      else state.lightReaderTheme = t;
      syncAppearanceAndTheme();
      return;
    }

    const popThemeBtn = e.target.closest('[data-pop-theme]');
    if (popThemeBtn) {
      const t = popThemeBtn.dataset.popTheme;
      state.appearance = (t === 'black' || t === 'gray') ? 'dark' : 'light';
      if (state.appearance === 'dark') state.darkReaderTheme = t;
      else state.lightReaderTheme = t;
      syncAppearanceAndTheme();
      return;
    }

    const card = e.target.closest('[data-interactive="card"]');
    if (card) {
      state.hero.itemId = card.dataset.itemId;
      selectBoard('ipad-hero', false);
      refreshHeroOnly();
      return;
    }

    const actionEl = e.target.closest('[data-action]');
    if (actionEl) {
      const act = actionEl.dataset.action;
      if (act === 'set-channel') {
        state.hero.channel = actionEl.dataset.channel;
      } else if (act === 'toggle-comments') {
        state.hero.stage = state.hero.stage === 'comments' ? 'browse' : 'comments';
        state.hero.showAa = false;
      } else if (act === 'close-comments') {
        state.hero.stage = 'browse';
      } else if (act === 'toggle-focus') {
        state.hero.stage = state.hero.stage === 'focus' ? 'browse' : 'focus';
        state.hero.showAa = false;
      } else if (act === 'toggle-aa') {
        state.hero.showAa = !state.hero.showAa;
      } else if (act === 'font-dec') {
        state.hero.fontSize = Math.max(14, state.hero.fontSize - 1);
      } else if (act === 'font-inc') {
        state.hero.fontSize = Math.min(24, state.hero.fontSize + 1);
      } else if (act === 'width-standard') {
        state.hero.widthMode = 'standard';
      } else if (act === 'width-wide') {
        state.hero.widthMode = 'wide';
      } else if (act === 'next-answer') {
        const idx = FEED_ITEMS.findIndex((x) => x.id === state.hero.itemId);
        state.hero.itemId = FEED_ITEMS[(idx + 1) % FEED_ITEMS.length].id;
      }
      selectBoard('ipad-hero', false);
      refreshHeroOnly();
    }
  });

  // Top Toolbar Buttons
  document.getElementById('zoomIn').addEventListener('click', () => zoomAt(state.scale * 1.2));
  document.getElementById('zoomOut').addEventListener('click', () => zoomAt(state.scale / 1.2));
  els.zoomReadout.addEventListener('click', () => zoomAt(1));
  document.getElementById('zoomFit').addEventListener('click', fitAll);

  els.toggleRedlines.addEventListener('click', () => {
    state.redlines = !state.redlines;
    document.body.classList.toggle('show-redlines', state.redlines);
    els.toggleRedlines.classList.toggle('is-active', state.redlines);
  });

  els.toggleLeft.addEventListener('click', () => {
    els.leftPanel.classList.toggle('is-collapsed');
    els.toggleLeft.classList.toggle('is-active', !els.leftPanel.classList.contains('is-collapsed'));
  });
  els.toggleRight.addEventListener('click', () => {
    els.rightPanel.classList.toggle('is-collapsed');
    els.toggleRight.classList.toggle('is-active', !els.rightPanel.classList.contains('is-collapsed'));
  });

  document.addEventListener('keydown', (e) => {
    if (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA') return;
    if (e.key === '0') fitAll();
    else if (e.key === '1') zoomAt(1);
    else if (e.key === '=' || e.key === '+') zoomAt(state.scale * 1.2);
    else if (e.key === '-') zoomAt(state.scale / 1.2);
    else if (e.key === 'd' || e.key === 'D') {
      state.appearance = state.appearance === 'light' ? 'dark' : 'light';
      syncAppearanceAndTheme();
    } else if (e.key === 'r' || e.key === 'R') {
      els.toggleRedlines.click();
    }
  });

  // Boot
  renderCanvas();
  syncAppearanceAndTheme();
  requestAnimationFrame(() => focusBoard('ipad-hero'));
})();
