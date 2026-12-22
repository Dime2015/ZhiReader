(() => {
  const {
    SVG, FEED_ITEMS, renderAvatar, renderFeedRow,
    renderReaderPane, renderCommentsPane, renderRail, renderPhoneTabBar, renderPadStatus
  } = window.ZhiDesignKit;

  const HOT_ITEMS = [
    { id: 'ans-1', rank: 1, title: '为什么现代数据库都在从 B+ 树转向 LSM-Tree？', heat: '2,840 万热度' },
    { id: 'ans-2', rank: 2, title: 'iPad mini 这种 8 寸级平板最舒服的排版边界在哪里？', heat: '1,920 万热度' },
    { id: 'ans-3', rank: 3, title: '日本储能电站这两年的实际度电收益拆解', heat: '1,340 万热度' },
    { id: 'ans-4', rank: 4, title: 'iOS 应用往 iPadOS 迁移时哪些手机直觉会让大屏难用？', heat: '980 万热度' }
  ];

  function renderMasterList(state) {
    const channel = state.channel || 'recommend';
    const selectedId = state.itemId || 'ans-1';
    let listHTML = '';
    if (channel === 'hot') {
      listHTML = HOT_ITEMS.map((h) => `
        <div class="hot-row ${selectedId === h.id ? 'is-selected' : ''}" data-interactive="card" data-item-id="${h.id}">
          <div class="hot-rank ${h.rank <= 3 ? 'top' : ''}">${h.rank}</div>
          <div style="flex:1;min-width:0">
            <div class="row-title" style="font-size:15.5px;margin-bottom:4px">${h.title}</div>
            <div style="font-size:11.5px;color:var(--zr-tertiary)">${h.heat}</div>
          </div>
        </div>
      `).join('');
    } else if (channel === 'daily') {
      listHTML = FEED_ITEMS.slice(0, 3).map((item) => `
        <div class="feed-row ${selectedId === item.id ? 'is-selected' : ''}" data-interactive="card" data-item-id="${item.id}">
          <div style="font-size:11px;font-weight:600;color:#1E8FA5;margin-bottom:4px">知乎日报 · 今日精选</div>
          <h4 class="row-title">${item.title}</h4>
          <p class="row-excerpt">${item.author} · ${item.excerpt}</p>
        </div>
      `).join('');
    } else {
      const items = channel === 'follow' ? [FEED_ITEMS[1], FEED_ITEMS[2], FEED_ITEMS[0]] : FEED_ITEMS;
      listHTML = items.map((item) => renderFeedRow(item, {
        selected: item.id === selectedId,
        interactive: true
      })).join('');
    }

    const channels = [
      { id: 'recommend', label: '推荐' },
      { id: 'follow', label: '关注' },
      { id: 'hot', label: '热榜' },
      { id: 'daily', label: '日报' }
    ];

    return `
      <div class="ipad-master is-ipad-list" style="width:376px" data-stop-pan="true">
        ${renderPadStatus(true)}
        <div class="channel-bar is-ipad">
          <div class="channel-tabs">
            ${channels.map((c) => `
              <button type="button" class="channel-tab ${channel === c.id ? 'is-active' : ''}" data-action="set-channel" data-channel="${c.id}">${c.label}</button>
            `).join('')}
          </div>
        </div>
        <div class="hairline-h"></div>
        <div class="feed-scroll">${listHTML}</div>
      </div>
    `;
  }

  function renderHeroArtboard(heroState) {
    const item = FEED_ITEMS.find((x) => x.id === heroState.itemId) || FEED_ITEMS[0];
    const stage = heroState.stage; // 'browse' | 'comments' | 'focus'
    const baseMeasure = heroState.widthMode === 'wide' ? 680 : (stage === 'comments' ? 580 : stage === 'focus' ? 640 : 600);

    return `
      <div class="ipad-shell">
        ${stage === 'focus' ? '' : renderRail('home')}
        <div class="ipad-stage">
          ${stage === 'browse' ? renderMasterList(heroState) : ''}
          <div class="ipad-detail">
            ${stage !== 'browse' ? `<div style="position:absolute;top:0;left:0;right:0;z-index:2;pointer-events:none">${renderPadStatus(true)}</div>` : ''}
            ${stage !== 'browse' ? `<div style="height:22px;background:var(--rd-bg);flex-shrink:0"></div>` : `<div style="height:24px;background:var(--rd-bg);flex-shrink:0">${renderPadStatus(true)}</div>`}
            <div style="flex:1;min-height:0">
              ${renderReaderPane(item, {
                isPad: true,
                interactive: true,
                fontSize: heroState.fontSize,
                measure: baseMeasure,
                commentsActive: stage === 'comments',
                focusMode: stage === 'focus',
                showAa: heroState.showAa,
                widthMode: heroState.widthMode
              })}
            </div>
          </div>
          ${stage === 'comments' ? renderCommentsPane(item, { interactive: true }) : ''}
        </div>
        <div class="home-indicator"></div>
      </div>
    `;
  }

  const IPAD_ARTBOARDS = [
    // ========== SECTION 02: LANDSCAPE 1158 x 756 ==========
    {
      id: 'ipad-hero',
      section: '02 · iPadOS 横屏核心舞台（iPad mini A20 Pro · 1158 × 756 pt）',
      title: 'iPad 横屏 · 01 首页主从双栏（可交互原型）',
      width: 1158,
      height: 756,
      deviceClass: 'device-ipad',
      isInteractiveHero: true,
      redlines: [
        { type: 'v', x: 80, label: 'Rail 80pt', lx: 8, ly: 66 },
        { type: 'v', x: 456, label: '列表 376pt', lx: 220, ly: 66 },
        { type: 'tag', text: '阅读舞台 702pt（居中行宽 600pt）', lx: 710, ly: 66 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 横屏 · 1158 × 756 pt',
        breakpoint: 'wideLandscape (≥ 960pt)',
        columns: '80pt 图标轨 | 376pt 信息流 | 702pt 阅读器 (600pt 行宽)',
        notes: [
          '【可直接在画板内点击交互】点击「推荐/关注/热榜/日报」、点击左侧任意卡片、点击右下角「💬 评论」、点击左上角「◧」切沉浸模式、点击「Aa」测试原位排版气泡！',
          '采用「双栏舞台切换（Two-Pane Stage Shift）」：不把 8.3 寸屏强拆成 3 列细条，而是在「浏览+阅读」「阅读+评论」「沉浸阅读」之间无缝切换。'
        ],
        tokens: ['PadShellView', 'PadIconRail (80pt)', 'StageMode.browseAndRead', 'AppSettings.pad.*']
      },
      render: (heroState) => renderHeroArtboard(heroState)
    },
    {
      id: 'ipad-read-comments',
      section: '02 · iPadOS 横屏核心舞台（iPad mini A20 Pro · 1158 × 756 pt）',
      title: 'iPad 横屏 · 02 阅读 + 评论对照（核心场景定格）',
      width: 1158,
      height: 756,
      deviceClass: 'device-ipad',
      redlines: [
        { type: 'v', x: 80, label: 'Rail 80pt', lx: 8, ly: 66 },
        { type: 'v', x: 758, label: '正文 678pt（行宽 580pt）', lx: 350, ly: 66 },
        { type: 'tag', text: '评论侧栏 400pt', lx: 910, ly: 66 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 横屏 · 1158 × 756 pt',
        breakpoint: 'wideLandscape · Stage B',
        columns: '80pt 图标轨 | 678pt 正文（580pt 行宽） | 400pt 常驻评论侧栏',
        notes: [
          '点击底栏「评论」图标后，自动收起左栏信息流，腾出 400pt 右侧常驻评论侧栏，正文保持 580pt 居中行宽不被遮挡。',
          '评论区内含完整「最热 / 最新」切换、层级回复、知乎表情/图片、可点击链接以及底部「友善地说点什么…」快捷写评条。',
          '点击评论右上角「×」或再次点底栏评论图标，平滑退回「列表 + 阅读」双栏。'
        ],
        tokens: ['StageMode.readAndComments', 'CommentsView(isEmbedded: true)', 'ReaderFloatingBar']
      },
      render: () => `
        <div class="ipad-shell">
          ${renderRail('home')}
          <div class="ipad-stage">
            <div class="ipad-detail">
              <div style="height:22px;background:var(--rd-bg);flex-shrink:0">${renderPadStatus(true)}</div>
              <div style="flex:1;min-height:0">
                ${renderReaderPane(FEED_ITEMS[0], { isPad: true, fontSize: 17, measure: 580, commentsActive: true })}
              </div>
            </div>
            ${renderCommentsPane(FEED_ITEMS[0], { interactive: false })}
          </div>
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ipad-focus-aa',
      section: '02 · iPadOS 横屏核心舞台（iPad mini A20 Pro · 1158 × 756 pt）',
      title: 'iPad 横屏 · 03 沉浸阅读 + 原位 Aa 排版气泡',
      width: 1158,
      height: 756,
      deviceClass: 'device-ipad',
      redlines: [
        { type: 'v', x: 259, label: '左留白 259pt', lx: 110, ly: 96 },
        { type: 'v', x: 899, label: '黄金阅读行宽 640pt', lx: 520, ly: 96 },
        { type: 'tag', text: 'Aa Popover 312pt', lx: 800, ly: 140 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 横屏 · 1158 × 756 pt',
        breakpoint: 'wideLandscape · Stage C (Focus)',
        columns: '1158pt 纸面 · 居中 640pt 黄金行宽 · 左右各 259pt 呼吸留白',
        notes: [
          '点击左上角「◧」隐藏图标轨与列表，整块屏幕化为纯净纸面，适合长文精读。',
          '点击「Aa」在按钮正下方弹出 312pt 原位 Popover（不弹出遮罩 Sheet，实时预览字号/页宽/背景切换）。',
          'iPad 独立存储 `pad.readerFontSize`（默认 17pt）与 `pad.readingWidth`（适中 600 / 宽 680），不干扰 iPhone 设置。'
        ],
        tokens: ['StageMode.focusRead', 'ReaderSettingsSheet (.popover)', 'AppSettings.pad.*']
      },
      render: () => `
        <div class="ipad-shell" style="background:var(--rd-bg)">
          <div class="ipad-stage">
            <div class="ipad-detail">
              <div style="height:22px;background:var(--rd-bg);flex-shrink:0">${renderPadStatus(false)}</div>
              <div style="flex:1;min-height:0">
                ${renderReaderPane(FEED_ITEMS[1], { isPad: true, fontSize: 17, measure: 640, focusMode: true, showAa: true, widthMode: 'standard' })}
              </div>
            </div>
          </div>
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ipad-question',
      section: '02 · iPadOS 横屏核心舞台（iPad mini A20 Pro · 1158 × 756 pt）',
      title: 'iPad 横屏 · 04 问题页双栏（问题详情 + 回答列表 / 阅读）',
      width: 1158,
      height: 756,
      deviceClass: 'device-ipad',
      redlines: [
        { type: 'v', x: 80, label: 'Rail 80pt', lx: 8, ly: 66 },
        { type: 'v', x: 468, label: '问题与回答流 388pt', lx: 195, ly: 66 },
        { type: 'tag', text: '回答阅读区 690pt', lx: 740, ly: 66 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 横屏 · 1158 × 756 pt',
        breakpoint: 'wideLandscape',
        columns: '80pt Rail | 388pt 问题头 + 回答列表 | 690pt 当前回答阅读',
        notes: [
          '从任意回答标题进入问题页时，左栏固定显示话题标签、问题标题、关注问题 / 写回答按钮及排序回答列表。',
          '点选左侧不同回答，右侧阅读器直接切换；右下角「下一个回答」按钮同样同步左栏高亮项。'
        ],
        tokens: ['QuestionView', 'QuestionTopicChips', 'Route.writeAnswer']
      },
      render: () => `
        <div class="ipad-shell">
          ${renderRail('home')}
          <div class="ipad-stage">
            <div class="ipad-master is-ipad-list" style="width:388px">
              ${renderPadStatus(true)}
              <div style="height:40px;padding:0 12px;display:flex;align-items:center;gap:8px;border-bottom:0.5px solid var(--zr-hairline)">
                <span>${SVG.back(16)}</span>
                <span style="font-size:13.5px;font-weight:600;flex:1">问题 · 248 个回答</span>
                <span>${SVG.share(15)}</span>
              </div>
              <div style="padding:14px 16px;border-bottom:6px solid var(--zr-grouped)">
                <div style="display:flex;gap:6px;margin-bottom:8px">
                  <span style="font-size:11px;padding:2px 8px;border-radius:99px;background:var(--zr-blue-tint);color:var(--zr-blue-text)">数据库</span>
                  <span style="font-size:11px;padding:2px 8px;border-radius:99px;background:var(--zr-blue-tint);color:var(--zr-blue-text)">存储引擎</span>
                </div>
                <div style="font-family:var(--font-song);font-size:17px;font-weight:700;line-height:1.4;margin-bottom:6px">为什么现代数据库都在从 B+ 树转向 LSM-Tree，而在读密集场景又把缓存做回树结构？</div>
                <div style="font-size:12px;color:var(--zr-secondary);margin-bottom:10px">4,820 人关注 · 248 个回答 · 68.4 万次浏览</div>
                <div style="display:flex;gap:8px">
                  <button type="button" style="flex:1;height:32px;border-radius:8px;background:var(--zr-blue);color:var(--zr-on-blue);font-size:12.5px;font-weight:600">关注问题</button>
                  <button type="button" style="flex:1;height:32px;border-radius:8px;border:1px solid var(--zr-outline);font-size:12.5px;font-weight:600">写回答</button>
                </div>
              </div>
              <div style="padding:9px 16px;display:flex;justify-content:space-between;font-size:12px;color:var(--zr-secondary);border-bottom:0.5px solid var(--zr-hairline)">
                <span>默认排序</span><span>按赞同 ⌄</span>
              </div>
              <div class="feed-scroll">
                ${[FEED_ITEMS[0], FEED_ITEMS[1], FEED_ITEMS[3]].map((it, idx) => `
                  <div class="feed-row ${idx === 0 ? 'is-selected' : ''}">
                    <div class="author-row">${renderAvatar(it.initial, it.color, 22)}<span class="author-name">${it.author}</span><span class="author-headline">${it.headline}</span></div>
                    <p class="row-excerpt" style="-webkit-line-clamp:3;color:var(--zr-body)">${it.paragraphs[0]}</p>
                    <div class="row-footer"><span class="vote-capsule">${SVG.up(10, true)} ${it.votes}</span><span class="comment-count">${SVG.comment(13)} ${it.comments}</span></div>
                  </div>
                `).join('')}
              </div>
            </div>
            <div class="ipad-detail">
              <div style="height:22px;background:var(--rd-bg);flex-shrink:0">${renderPadStatus(true)}</div>
              <div style="flex:1;min-height:0">${renderReaderPane(FEED_ITEMS[0], { isPad: true, fontSize: 17, measure: 590 })}</div>
            </div>
          </div>
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ipad-collections',
      section: '02 · iPadOS 横屏核心舞台（iPad mini A20 Pro · 1158 × 756 pt）',
      title: 'iPad 横屏 · 05 收藏夹双栏',
      width: 1158,
      height: 756,
      deviceClass: 'device-ipad',
      redlines: [
        { type: 'v', x: 80, label: 'Rail 80pt', lx: 8, ly: 66 },
        { type: 'v', x: 480, label: '收藏夹目录 400pt', lx: 205, ly: 66 },
        { type: 'tag', text: '选中夹内容 678pt', lx: 740, ly: 66 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 横屏 · 1158 × 756 pt',
        breakpoint: 'wideLandscape',
        columns: '80pt Rail | 400pt 收藏夹导航 | 678pt 夹内条目列表',
        notes: [
          '默认选中「默认收藏夹」并在右侧直接展示条目；切换左侧任意封面卡片时右侧瞬时更新。',
          '右栏内点击某条收藏内容时，可平滑将右栏切换为阅读器并保留返回夹内列表的顶部路径。'
        ],
        tokens: ['CollectionsView', 'CollectionContentView', 'CollectionHeroCard']
      },
      render: () => `
        <div class="ipad-shell">
          ${renderRail('collections')}
          <div class="ipad-stage">
            <div class="ipad-master" style="width:400px">
              ${renderPadStatus(true)}
              <div class="lib-header">
                <div><h2>收藏</h2><span class="lib-caption">6 个收藏夹 · 248 条内容</span></div>
              </div>
              <div class="underline-tabs">
                <span class="u-tab is-active">我创建的</span>
                <span class="u-tab">我关注的</span>
              </div>
              <div class="hairline-h"></div>
              <div class="feed-scroll">
                <div class="hero-card" style="border-color:var(--zr-blue);background:var(--zr-active-row)">
                  <div style="display:flex;justify-content:space-between;margin-bottom:6px">
                    <strong style="font-size:15px;color:var(--zr-blue-text)">默认收藏夹</strong>
                    <span style="font-size:11.5px;color:var(--zr-blue-text)">126 条</span>
                  </div>
                  <div style="font-size:12.5px;color:var(--zr-secondary)">最近 · 为什么现代数据库都在从 B+ 树转向 LSM-Tree…</div>
                </div>
                <div style="padding:2px 16px 8px;font-size:12px;color:var(--zr-secondary);display:flex;justify-content:space-between">
                  <span>收藏夹 · 5</span><span>按更新排序 ⌄</span>
                </div>
                <div class="folder-grid">
                  <div class="folder-card"><strong style="font-size:13.5px;display:block;margin-bottom:4px">系统架构手记</strong><span style="font-size:11.5px;color:var(--zr-secondary)">42 条</span></div>
                  <div class="folder-card"><strong style="font-size:13.5px;display:block;margin-bottom:4px">日本能源与产业</strong><span style="font-size:11.5px;color:var(--zr-secondary)">29 条</span></div>
                  <div class="folder-card"><strong style="font-size:13.5px;display:block;margin-bottom:4px">SwiftUI 细节打磨</strong><span style="font-size:11.5px;color:var(--zr-secondary)">31 条</span></div>
                  <div class="folder-card"><strong style="font-size:13.5px;display:block;margin-bottom:4px">长期投资备忘</strong><span style="font-size:11.5px;color:var(--zr-secondary)">20 条</span></div>
                </div>
              </div>
            </div>
            <div class="ipad-detail is-ipad-list" style="background:var(--zr-bg)">
              ${renderPadStatus(true)}
              <div style="height:44px;padding:0 22px;display:flex;align-items:center;justify-content:space-between;border-bottom:0.5px solid var(--zr-hairline)">
                <div><strong style="font-family:var(--font-song);font-size:18px">默认收藏夹</strong> <span style="font-size:12px;color:var(--zr-secondary);margin-left:8px">126 条内容</span></div>
                <div style="display:flex;gap:12px;color:var(--zr-secondary)">${SVG.share(16)} ${SVG.more(16)}</div>
              </div>
              <div class="feed-scroll" style="padding:8px 24px">
                <div style="max-width:620px;margin:0 auto">
                  ${FEED_ITEMS.map((item) => renderFeedRow(item)).join('')}
                </div>
              </div>
            </div>
          </div>
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ipad-history',
      section: '02 · iPadOS 横屏核心舞台（iPad mini A20 Pro · 1158 × 756 pt）',
      title: 'iPad 横屏 · 06a 历史双栏（本机/云端 + 即时续读）',
      width: 1158,
      height: 756,
      deviceClass: 'device-ipad',
      redlines: [
        { type: 'v', x: 80, label: 'Rail 80pt', lx: 8, ly: 66 },
        { type: 'v', x: 468, label: '历史记录流 388pt', lx: 195, ly: 66 },
        { type: 'tag', text: '续读阅读区 690pt', lx: 740, ly: 66 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 横屏 · 1158 × 756 pt',
        breakpoint: 'wideLandscape',
        columns: '80pt Rail | 388pt 本机/云端分组列表 | 690pt 即时续读阅读器',
        notes: [
          '保留内容类型徽标（回答/文章/想法/视频）与阅读进度百分比，点击条目直接在右侧恢复到上次阅读锚点。',
          '「清除」仅作用于「仅本机」页签，与现网安全策略一致。'
        ],
        tokens: ['HistoryView', 'LocalHistoryStore', 'ScrollRestoration']
      },
      render: () => `
        <div class="ipad-shell">
          ${renderRail('history')}
          <div class="ipad-stage">
            <div class="ipad-master is-ipad-list" style="width:388px">
              ${renderPadStatus(true)}
              <div class="lib-header">
                <h2>历史</h2>
                <div style="display:flex;align-items:center;gap:12px;font-size:13px;color:var(--zr-secondary)"><span>清除</span></div>
              </div>
              <div class="underline-tabs">
                <span class="u-tab is-active">仅本机</span>
                <span class="u-tab">知乎云端</span>
              </div>
              <div class="hairline-h"></div>
              <div class="feed-scroll" style="background:var(--zr-grouped)">
                <div style="padding:10px 16px 4px;font-size:11.5px;font-weight:600;color:var(--zr-secondary)">今天</div>
                <div style="background:var(--zr-surface);border-top:0.5px solid var(--zr-hairline);border-bottom:0.5px solid var(--zr-hairline)">
                  ${[
                    { item: FEED_ITEMS[0], badge: '回答', bColor: '#056DE8', prog: '已读 62%', sel: true },
                    { item: FEED_ITEMS[1], badge: '文章', bColor: '#C77700', prog: '已读 35%', sel: false },
                    { item: FEED_ITEMS[2], badge: '专栏', bColor: '#1E8FA5', prog: '已读 90%', sel: false },
                    { item: FEED_ITEMS[3], badge: '问题', bColor: '#7B61FF', prog: '刚打开', sel: false }
                  ].map((r) => `
                    <div class="feed-row ${r.sel ? 'is-selected' : ''}">
                      <div style="margin-bottom:5px;display:flex;align-items:center;justify-content:space-between">
                        <span><span class="type-badge" style="background:${r.bColor}">${r.badge}</span><span style="font-size:12px;color:var(--zr-secondary)">${r.item.author}</span></span>
                        <span style="font-size:11px;color:var(--zr-blue-text);font-weight:600">${r.prog}</span>
                      </div>
                      <h4 class="row-title" style="font-size:15px">${r.item.title}</h4>
                    </div>
                  `).join('')}
                </div>
              </div>
            </div>
            <div class="ipad-detail">
              <div style="height:22px;background:var(--rd-bg);flex-shrink:0">${renderPadStatus(true)}</div>
              <div style="flex:1;min-height:0">${renderReaderPane(FEED_ITEMS[0], { isPad: true, fontSize: 17, measure: 590 })}</div>
            </div>
          </div>
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ipad-account',
      section: '02 · iPadOS 横屏核心舞台（iPad mini A20 Pro · 1158 × 756 pt）',
      title: 'iPad 横屏 · 06b 我的 & 消息中心双栏',
      width: 1158,
      height: 756,
      deviceClass: 'device-ipad',
      redlines: [
        { type: 'v', x: 80, label: 'Rail 80pt', lx: 8, ly: 66 },
        { type: 'v', x: 468, label: '我的 & 消息列表 388pt', lx: 185, ly: 66 },
        { type: 'tag', text: '消息详情 / 对话 690pt', lx: 720, ly: 66 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 横屏 · 1158 × 756 pt',
        breakpoint: 'wideLandscape',
        columns: '80pt Rail | 388pt 账号与消息分类 | 690pt 通知/私信对话',
        notes: [
          '左侧点击「评论 / 赞同 / 收藏 / 新增关注」或具体私信联系人，右侧直接加载对应消息流或聊天对话。',
          '设置（外观/独立 iPad 排版/内容过滤/缓存）可从左下角齿轮直接弹出舒适尺寸 Sheet/Popover。'
        ],
        tokens: ['AccountView', 'NotificationsView', 'ConversationView', 'NotificationCategoryView']
      },
      render: () => `
        <div class="ipad-shell">
          ${renderRail('account')}
          <div class="ipad-stage">
            <div class="ipad-master" style="width:388px;background:var(--zr-grouped)">
              <div class="me-cover" style="height:120px">
                <div class="status-bar" style="color:#FFF"><span>14:51</span><span>Wi-Fi 94%</span></div>
              </div>
              <div style="padding:0 16px;margin-top:-28px;position:relative;z-index:2;display:flex;align-items:flex-end;gap:10px;margin-bottom:10px">
                <div style="padding:3px;border-radius:50%;background:var(--zr-grouped)">${renderAvatar('潘', '#056DE8', 56)}</div>
                <div style="padding-bottom:2px"><strong style="font-family:var(--font-song);font-size:18px">知读读者</strong> <span style="font-size:11.5px;color:var(--zr-secondary)">· 84 关注 · 1,420 获赞</span></div>
              </div>
              <div class="me-card">
                <div style="display:flex;justify-content:space-between;align-items:center">
                  <strong style="font-size:14px">消息</strong>
                  <span style="font-size:11.5px;color:var(--zr-blue)">全部已读</span>
                </div>
                <div class="me-tiles">
                  <div class="me-tile" style="background:var(--zr-active-row);border:1px solid var(--zr-blue)"><span class="me-tile-badge">3</span><div>💬</div><div style="font-size:11px;margin-top:2px;font-weight:600;color:var(--zr-blue-text)">评论</div></div>
                  <div class="me-tile"><span class="me-tile-badge">5</span><div>▲</div><div style="font-size:11px;margin-top:2px">赞同</div></div>
                  <div class="me-tile"><div>☆</div><div style="font-size:11px;margin-top:2px">收藏</div></div>
                  <div class="me-tile"><div>👤</div><div style="font-size:11px;margin-top:2px">新增关注</div></div>
                </div>
              </div>
              <div class="me-card">
                <strong style="font-size:14px;display:block;margin-bottom:6px">最近私信</strong>
                <div style="display:flex;align-items:center;gap:10px;padding:7px 0;border-bottom:0.5px solid var(--zr-hairline)">
                  ${renderAvatar('陈', '#2B6CB0', 32)}
                  <div style="flex:1;min-width:0"><div style="font-size:13px;font-weight:600">陈致远</div><div style="font-size:11.5px;color:var(--zr-secondary)">那篇 NVMe 评测我补了测试脚本…</div></div>
                  <span style="font-size:11px;color:var(--zr-tertiary)">12:30</span>
                </div>
                <div style="display:flex;align-items:center;gap:10px;padding:7px 0">
                  ${renderAvatar('林', '#0E9A70', 32)}
                  <div style="flex:1;min-width:0"><div style="font-size:13px;font-weight:600">林书桓</div><div style="font-size:11.5px;color:var(--zr-secondary)">收到，iPad mini 到手后我量一下边距</div></div>
                  <span style="font-size:11px;color:var(--zr-tertiary)">昨天</span>
                </div>
              </div>
            </div>
            <div class="ipad-detail" style="background:var(--zr-bg)">
              ${renderPadStatus(true)}
              <div style="height:44px;padding:0 22px;display:flex;align-items:center;justify-content:space-between;border-bottom:0.5px solid var(--zr-hairline)">
                <strong style="font-family:var(--font-song);font-size:18px">评论与回复 · 3 条未读</strong>
                <span style="font-size:12.5px;color:var(--zr-blue)">标记已读</span>
              </div>
              <div class="feed-scroll" style="padding:12px 26px">
                <div style="max-width:600px;margin:0 auto">
                  ${[
                    { who: '张无忌', c: '#1E8FA5', act: '回复了你的评论', body: '关闭设备端 GC 之后 P99 尾延迟掉了一个数量级。', ref: '为什么现代数据库都在从 B+ 树转向 LSM-Tree…', time: '14 分钟前' },
                    { who: 'kestrel', c: '#7B61FF', act: '赞同并评论了你的回答', body: '实测 iPad mini 横屏 600pt 栏宽看长文眼睛确实不累。', ref: 'iPad mini 最舒服的排版边界在哪里？', time: '2 小时前' },
                    { who: 'Momo', c: '#D97706', act: '回复了你', body: '感谢整理，已经把这几篇加入默认收藏夹。', ref: 'iOS 应用往 iPadOS 迁移的常见误区', time: '昨天 21:08' }
                  ].map((n) => `
                    <div style="padding:13px 0;border-bottom:0.5px solid var(--zr-hairline);display:flex;gap:12px">
                      ${renderAvatar(n.who[0], n.c, 34)}
                      <div style="flex:1">
                        <div style="font-size:13px;margin-bottom:4px"><strong>${n.who}</strong> <span style="color:var(--zr-secondary)">${n.act}</span> · <span style="font-size:11.5px;color:var(--zr-tertiary)">${n.time}</span></div>
                        <div style="font-size:14px;line-height:1.5;color:var(--zr-ink);margin-bottom:6px">${n.body}</div>
                        <div style="padding:7px 10px;border-radius:8px;background:var(--zr-grouped);font-size:12px;color:var(--zr-secondary)">${n.ref}</div>
                      </div>
                    </div>
                  `).join('')}
                </div>
              </div>
            </div>
          </div>
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ipad-search',
      section: '02 · iPadOS 横屏核心舞台（iPad mini A20 Pro · 1158 × 756 pt）',
      title: 'iPad 横屏 · 07 搜索双栏（筛选 + 即时预览）',
      width: 1158,
      height: 756,
      deviceClass: 'device-ipad',
      redlines: [
        { type: 'v', x: 80, label: 'Rail 80pt', lx: 8, ly: 66 },
        { type: 'v', x: 480, label: '搜索与筛选 400pt', lx: 205, ly: 66 },
        { type: 'tag', text: '结果阅读预览 678pt', lx: 740, ly: 66 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 横屏 · 1158 × 756 pt',
        breakpoint: 'wideLandscape',
        columns: '80pt Rail | 400pt 搜索框+类型+排序筛选 | 678pt 即时阅读',
        notes: [
          '边点选左侧搜索结果、边在右侧阅读完整回答，不必像手机端那样反复进退列表验证是不是想找的那篇。',
          '保留关键词高亮（Palette.highlight）与「排序 / 时间」筛选胶囊。'
        ],
        tokens: ['SearchView', 'SearchTypeBar', 'Palette.highlight']
      },
      render: () => `
        <div class="ipad-shell">
          ${renderRail('search')}
          <div class="ipad-stage">
            <div class="ipad-master is-ipad-list" style="width:400px">
              ${renderPadStatus(true)}
              <div style="padding:8px 16px;display:flex;align-items:center;gap:8px">
                <div style="flex:1;height:34px;border-radius:10px;background:var(--zr-chip);padding:0 10px;display:flex;align-items:center;gap:7px;font-size:13.5px">
                  ${SVG.search(14)}<span>LSM-Tree 写放大</span>
                </div>
              </div>
              <div class="underline-tabs" style="padding-top:4px">
                <span class="u-tab is-active">综合</span>
                <span class="u-tab">回答</span>
                <span class="u-tab">文章</span>
                <span class="u-tab">用户</span>
              </div>
              <div style="padding:6px 16px 8px;display:flex;gap:8px;border-bottom:0.5px solid var(--zr-hairline)">
                <span style="font-size:11.5px;padding:4px 10px;border-radius:99px;background:var(--zr-chip)">排序：赞同最多 ⌄</span>
                <span style="font-size:11.5px;padding:4px 10px;border-radius:99px;background:var(--zr-chip)">时间：一年内 ⌄</span>
              </div>
              <div class="feed-scroll">
                <div class="feed-row is-selected">
                  <div class="author-row">${renderAvatar('陈', '#2B6CB0', 22)}<span class="author-name">陈致远</span></div>
                  <h4 class="row-title">为什么现代数据库都在从 B+ 树转向 <mark style="background:var(--zr-highlight);color:inherit;padding:0 2px;border-radius:3px">LSM-Tree</mark>？</h4>
                  <p class="row-excerpt">把随机写转化为顺序追加，把<mark style="background:var(--zr-highlight);color:inherit;padding:0 2px;border-radius:3px">写放大</mark>留在后台 Compaction…</p>
                  <div class="row-footer"><span class="vote-capsule">${SVG.up(10, true)} 2.4k</span><span class="comment-count">${SVG.comment(13)} 312</span></div>
                </div>
                ${renderFeedRow(FEED_ITEMS[3])}
              </div>
            </div>
            <div class="ipad-detail">
              <div style="height:22px;background:var(--rd-bg);flex-shrink:0">${renderPadStatus(true)}</div>
              <div style="flex:1;min-height:0">${renderReaderPane(FEED_ITEMS[0], { isPad: true, fontSize: 17, measure: 590 })}</div>
            </div>
          </div>
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ipad-write',
      section: '02 · iPadOS 横屏核心舞台（iPad mini A20 Pro · 1158 × 756 pt）',
      title: 'iPad 横屏 · 08 写回答居中工作台',
      width: 1158,
      height: 756,
      deviceClass: 'device-ipad',
      redlines: [
        { type: 'tag', text: '居中创作卡片 680 × 640 pt', lx: 480, ly: 32 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 横屏 · 1158 × 756 pt',
        breakpoint: 'wideLandscape · Modal Sheet',
        columns: '背景模糊保留问题上下文 + 居中 680 × 640 pt 编辑器',
        notes: [
          '不把写回答编辑器铺满 1158pt 全宽，防止编辑一行文字过长且格式工具栏按钮过于分散。',
          '采用 680×640pt 居中 Sheet，与黄金阅读行宽一致，连接外接键盘或分屏打字时焦点集中。'
        ],
        tokens: ['WriteAnswerView', 'AnswerTextEditor', 'AnswerEditorToolbar']
      },
      render: () => `
        <div class="ipad-shell">
          ${renderRail('home')}
          <div class="ipad-stage" style="filter:blur(2px);opacity:0.45">
            ${renderMasterList({ channel: 'recommend', itemId: 'ans-1' })}
            <div class="ipad-detail">${renderReaderPane(FEED_ITEMS[0], { isPad: true, fontSize: 17, measure: 600 })}</div>
          </div>
          <div class="modal-backdrop">
            <div class="write-sheet">
              <div style="height:50px;padding:0 18px;display:flex;align-items:center;justify-content:space-between;border-bottom:0.5px solid var(--zr-hairline)">
                <span style="font-size:14.5px;color:var(--zr-ink)">取消</span>
                <div style="display:flex;gap:8px">
                  <span style="padding:5px 14px;border-radius:99px;background:var(--zr-chip);font-size:13px;font-weight:500">预览</span>
                  <span style="padding:5px 14px;border-radius:99px;background:var(--zr-blue);color:var(--zr-on-blue);font-size:13px;font-weight:600">发布</span>
                </div>
              </div>
              <div style="padding:14px 24px 12px;border-bottom:0.5px solid var(--zr-hairline);background:var(--zr-grouped)">
                <div style="font-family:var(--font-song);font-size:16px;font-weight:700;line-height:1.4">为什么现代数据库都在从 B+ 树转向 LSM-Tree，而在读密集场景又把缓存做回树结构？</div>
              </div>
              <div style="flex:1;padding:20px 24px;font-family:var(--font-song);font-size:16.5px;line-height:1.8;color:var(--zr-body)">
                <p style="margin-top:0">从存储介质的成本曲线来看，随机写与顺序写的性能鸿沟在过去二十年并没有真正消失……</p>
                <p style="color:var(--zr-tertiary)">继续撰写回答…（已自动保存本地草稿）</p>
              </div>
              <div style="height:46px;padding:0 18px;border-top:0.5px solid var(--zr-hairline);background:var(--zr-grouped);display:flex;align-items:center;gap:18px;font-size:13.5px;font-weight:600;color:var(--zr-ink)">
                <span>H1</span><span>B</span><span>❝</span><span>•</span><span>—</span><span>🖼</span><span>🔗</span><span>@</span>
                <div style="flex:1"></div>
                <span style="font-size:12px;color:var(--zr-secondary);font-weight:400">评论与转载设置 ⚙</span>
              </div>
            </div>
          </div>
          <div class="home-indicator"></div>
        </div>
      `
    },

    // ========== SECTION 03: PORTRAIT 756x1158 & SPLIT 574x756 ==========
    {
      id: 'ipad-portrait-home',
      section: '03 · iPadOS 竖屏与分屏自适应（756×1158 pt & 574×756 pt）',
      title: 'iPad 竖屏 · 首页信息流（756 × 1158 pt）',
      width: 756,
      height: 1158,
      deviceClass: 'device-ipad',
      redlines: [
        { type: 'v', x: 58, label: '左留白 58pt', lx: 8, ly: 86 },
        { type: 'v', x: 698, label: '居中列表最大栏宽 640pt', lx: 310, ly: 86 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 竖屏 · 756 × 1158 pt',
        breakpoint: 'mediumPortrait (600pt ~ 959pt)',
        columns: '居中 640pt 单栏（两侧 58pt 边距）+ 底部拇指友好 Tab Bar',
        notes: [
          '竖屏单手持握（电子书姿态）时收起左侧图标轨，改回底部居中分布的 Tab Bar，不浪费水平宽度也不强制竖屏硬塞双栏。',
          '卡片流限制 maxWidth: 640pt 居中，文字行宽保持舒适阅读比例。'
        ],
        tokens: ['LayoutMode.mediumPortrait', 'portraitContentMaxWidth = 640']
      },
      render: () => `
        <div class="app-screen is-ipad-list">
          ${renderPadStatus(false)}
          <div style="width:100%;max-width:640px;margin:0 auto;flex:1;display:flex;flex-direction:column;min-height:0">
            <div class="channel-bar is-ipad">
              <div class="channel-tabs">
                <span class="channel-tab is-active">推荐</span>
                <span class="channel-tab">关注</span>
                <span class="channel-tab">热榜</span>
                <span class="channel-tab">日报</span>
              </div>
              <span>${SVG.search(17)}</span>
            </div>
            <div class="hairline-h"></div>
            <div class="feed-scroll">
              ${[...FEED_ITEMS, FEED_ITEMS[0], FEED_ITEMS[1]].map((item) => renderFeedRow(item)).join('')}
            </div>
          </div>
          ${renderPhoneTabBar('home').replace('class="ios-tab-bar"', 'class="ios-tab-bar ipad-portrait"')}
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ipad-portrait-reader',
      section: '03 · iPadOS 竖屏与分屏自适应（756×1158 pt & 574×756 pt）',
      title: 'iPad 竖屏 · 阅读器 + 右侧评论抽屉（756 × 1158 pt）',
      width: 756,
      height: 1158,
      deviceClass: 'device-ipad',
      redlines: [
        { type: 'v', x: 356, label: '右侧浮出评论抽屉 400pt', lx: 495, ly: 86 }
      ],
      spec: {
        device: 'iPad mini (A20 Pro) 竖屏 · 756 × 1158 pt',
        breakpoint: 'mediumPortrait (600pt ~ 959pt)',
        columns: '居中 620pt 阅读区 + 右侧 400pt 浮出评论抽屉',
        notes: [
          '竖屏类似一台 8.3 寸精装电纸书：正文以 620pt 行宽居中呈现。',
          '打开评论时从右侧滑出 400pt 评论抽屉（保留左半边正文透出），视觉连续性优于整屏遮罩弹窗。'
        ],
        tokens: ['LayoutMode.mediumPortrait', 'portraitDrawerWidth = 400']
      },
      render: () => `
        <div class="app-screen" style="background:var(--rd-bg)">
          ${renderPadStatus(false)}
          <div style="flex:1;min-height:0;position:relative">
            ${renderReaderPane(FEED_ITEMS[0], { isPad: true, fontSize: 17, measure: 620, hideSidebarBtn: true, commentsActive: true })}
            <div class="portrait-drawer">
              ${renderCommentsPane(FEED_ITEMS[0], { interactive: false })}
            </div>
          </div>
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ipad-split-compact',
      section: '03 · iPadOS 竖屏与分屏自适应（756×1158 pt & 574×756 pt）',
      title: 'iPad 分屏 1/2（574 × 756 pt）· 紧凑响应式降级',
      width: 574,
      height: 756,
      deviceClass: 'device-split',
      redlines: [
        { type: 'tag', text: 'width 574pt < 600pt → 自动切回 Compact', lx: 150, ly: 52 }
      ],
      spec: {
        device: 'iPad mini 横屏 1/2 Split View · 574 × 756 pt',
        breakpoint: 'compact (< 600pt)',
        columns: '自动退化为与 iPhone 同构的单栏 NavigationStack',
        notes: [
          '关键：不盲目使用 horizontalSizeClass，而是基于实测窗口宽度 `< 600pt` 自动降级为 Compact 模式。',
          '当用户从 1/2 分屏拖拽拉宽到全屏（≥ 960pt）时，当前阅读的 Route 无缝升级为右栏详情，列表状态不丢失。'
        ],
        tokens: ['LayoutMode.compact', 'ZhiReaderApp Adaptive Root']
      },
      render: () => `
        <div class="app-screen">
          ${renderPadStatus(true)}
          <div class="channel-bar">
            <div class="channel-tabs">
              <span class="channel-tab is-active">推荐</span>
              <span class="channel-tab">关注</span>
              <span class="channel-tab">热榜</span>
              <span class="channel-tab">日报</span>
            </div>
            <span>${SVG.search(17)}</span>
          </div>
          <div class="hairline-h"></div>
          <div class="feed-scroll">
            ${FEED_ITEMS.slice(0, 4).map((item) => renderFeedRow(item)).join('')}
          </div>
          ${renderPhoneTabBar('home').replace('height: 78px', '')}
          <div class="home-indicator"></div>
        </div>
      `
    },

    // ========== SECTION 04: DESIGN SYSTEM BOARD ==========
    {
      id: 'design-system-board',
      section: '04 · 设计规范与排版对照卡（Design System Board）',
      title: '色彩 Token · iPhone/iPad 独立字号 · 双栏舞台架构图',
      width: 1440,
      height: 820,
      deviceClass: 'device-board',
      spec: {
        device: '规范总览板 · 1440 × 820 pt',
        breakpoint: 'Design Tokens & Layout Engine',
        columns: '三栏规范矩阵：色彩 Token / 独立排版体系 / 断点与舞台状态机',
        notes: [
          '色彩 100% 沿用 Theme.swift（支持浅色/深灰，阅读器浅色限白米、深色限黑灰）。',
          '字号系统通过 storagePrefix ("pad.") 与 iPhone 完全隔离，iPad mini A20 Pro 326 ppi 默认正文 17pt。'
        ],
        tokens: ['Theme.swift', 'LayoutMetrics.swift', 'AppSettings(storagePrefix: "pad.")']
      },
      render: () => `
        <div class="ds-board">
          <div class="ds-header">
            <div>
              <h2>知读 ZhiReader · iPadOS (iPad mini A20 Pro) 设计系统规范</h2>
              <div style="font-size:12.5px;color:var(--zr-secondary);margin-top:4px">1158 × 756 pt 横屏主舞台 · 326 ppi · 100% 沿用现有 Palette 与 ReaderTheme 语义色板</div>
            </div>
            <span class="ins-pill" style="font-size:12px;padding:4px 10px">Stage 1 Design Contract · v1</span>
          </div>

          <div class="ds-grid">
            <div class="ds-card">
              <h3>1 · 语义色板与阅读器纸面主题</h3>
              <div class="ds-swatches">
                <div class="ds-swatch"><div class="ds-swatch-box" style="background:#FFFFFF"></div><strong>背景</strong><code>#FFFFFF / #111317</code></div>
                <div class="ds-swatch"><div class="ds-swatch-box" style="background:#F6F6F4"></div><strong>分组底</strong><code>#F6F6F4 / #0B0D10</code></div>
                <div class="ds-swatch"><div class="ds-swatch-box" style="background:#056DE8"></div><strong>知读蓝</strong><code>#056DE8 / #4C93FF</code></div>
                <div class="ds-swatch"><div class="ds-swatch-box" style="background:#EAF2FE"></div><strong>胶囊淡蓝</strong><code>#EAF2FE / #1B2B44</code></div>
                <div class="ds-swatch"><div class="ds-swatch-box" style="background:#FFFFFF"></div><strong>白 (浅)</strong><code>#FFFFFF · #222222</code></div>
                <div class="ds-swatch"><div class="ds-swatch-box" style="background:#F4ECDD"></div><strong>米 (浅)</strong><code>#F4ECDD · #3A2E22</code></div>
                <div class="ds-swatch"><div class="ds-swatch-box" style="background:#111317"></div><strong>黑 (深)</strong><code>#111317 · #D3D6DA</code></div>
                <div class="ds-swatch"><div class="ds-swatch-box" style="background:#3A3A3C"></div><strong>灰 (深)</strong><code>#3A3A3C · #E6E6E6</code></div>
              </div>
              <div style="font-size:12px;color:var(--zr-secondary);line-height:1.55;margin-top:4px">
                • 保持外观硬约束：浅色外观仅提供「白 / 米」，深色外观仅提供「黑 / 灰」。<br>
                • 双栏左侧激活态使用 <code>#F0F6FF / #182334</code> 底色 + 3pt 左侧 <code>Palette.blue</code> 竖条标识。
              </div>
            </div>

            <div class="ds-card">
              <h3>2 · iPhone vs iPad 独立排版参数（pad.* 隔离）</h3>
              <table class="ds-table">
                <thead>
                  <tr><th>参数项</th><th>iPhone (393pt)</th><th>iPad mini (桌面/床头视距)</th></tr>
                </thead>
                <tbody>
                  <tr><td>阅读正文字号</td><td>15 pt (13~21)</td><td><strong>17 pt</strong> (14~24)</td></tr>
                  <tr><td>阅读正文行高</td><td>1.75×</td><td><strong>1.80×</strong></td></tr>
                  <tr><td>双栏黄金行宽</td><td>全宽 (357pt)</td><td><strong>600 pt</strong>（宽 680 / 沉浸 640）</td></tr>
                  <tr><td>列表标题字号</td><td>15 pt 宋体粗</td><td><strong>16 pt</strong> 宋体粗</td></tr>
                  <tr><td>列表摘要字号</td><td>12.5 pt 苹方</td><td><strong>13.5 pt</strong> 苹方</td></tr>
                  <tr><td>排版设置容器</td><td>Sheet (.height 252)</td><td><strong>原位 .popover (312pt)</strong></td></tr>
                  <tr><td>评论查看方式</td><td>Sheet (.large)</td><td><strong>400pt 右侧常驻侧栏</strong></td></tr>
                </tbody>
              </table>
            </div>

            <div class="ds-card">
              <h3>3 · 三档宽度断点 & 双栏舞台状态机</h3>
              <div class="ds-flow">
                <div class="ds-stage-box">
                  <strong style="font-size:12px">Stage A · 横屏浏览与阅读 (≥ 960 pt)</strong>
                  <div class="ds-bar-mini">
                    <div style="width:72px;background:var(--zr-grouped)">80 Rail</div>
                    <div style="width:120px;background:var(--zr-surface);border-left:0.5px solid var(--zr-hairline);border-right:0.5px solid var(--zr-hairline)">376 列表</div>
                    <div style="flex:1;background:var(--zr-blue-tint);color:var(--zr-blue-text)">702 阅读（600 行宽）</div>
                  </div>
                </div>
                <div class="ds-stage-box">
                  <strong style="font-size:12px">Stage B · 阅读 + 评论对照（点💬自动切换）</strong>
                  <div class="ds-bar-mini">
                    <div style="width:72px;background:var(--zr-grouped)">80 Rail</div>
                    <div style="flex:1;background:var(--zr-blue-tint);color:var(--zr-blue-text)">678 阅读（580 行宽）</div>
                    <div style="width:130px;background:var(--zr-surface);border-left:0.5px solid var(--zr-hairline)">400 评论侧栏</div>
                  </div>
                </div>
                <div class="ds-stage-box">
                  <strong style="font-size:12px">Stage C · 沉浸阅读（点 ◧ 全屏）</strong>
                  <div class="ds-bar-mini">
                    <div style="flex:1;background:var(--zr-blue-tint);color:var(--zr-blue-text)">1158 纯净纸面 · 居中 640pt 行宽</div>
                  </div>
                </div>
                <div class="ds-stage-box">
                  <strong style="font-size:12px">Portrait (600–959pt) & Compact (&lt; 600pt)</strong>
                  <div style="font-size:11.5px;color:var(--zr-secondary);margin-top:4px">竖屏：640pt 居中单栏 + 底部 Tab Bar；分屏 &lt; 600pt 自动降级为 iPhone 单栈。</div>
                </div>
              </div>
            </div>
          </div>
        </div>
      `
    }
  ];

  window.ZhiDesignKit.IPAD_ARTBOARDS = IPAD_ARTBOARDS;
})();
