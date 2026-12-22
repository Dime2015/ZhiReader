(() => {
  const SVG = {
    up: (size = 13, filled = true) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="${filled ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 4.8L20.2 18.6H3.8Z"/></svg>`,
    down: (size = 13) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 19.2L3.8 5.4H20.2Z"/></svg>`,
    star: (size = 14, filled = false) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="${filled ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><polygon points="12 3.2 14.9 9.1 21.4 10 16.7 14.6 17.8 21 12 18 6.2 21 7.3 14.6 2.6 10 9.1 9.1"/></svg>`,
    comment: (size = 14) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="4.6" width="16" height="12" rx="4.2"/><path d="M7.2 15.8L6 20.2L10.8 16.5"/></svg>`,
    house: (size = 19, active = false) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="${active ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M3.5 10.5L12 3.5L20.5 10.5V19.5A1.5 1.5 0 0 1 19 21H5A1.5 1.5 0 0 1 3.5 19.5Z"/></svg>`,
    clock: (size = 19) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12.2L15 14"/></svg>`,
    person: (size = 19, active = false) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="${active ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="8" r="3.6"/><path d="M5 20.2C5.6 16.5 8.4 14.5 12 14.5C15.6 14.5 18.4 16.5 19 20.2"/></svg>`,
    search: (size = 17) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><circle cx="11" cy="11" r="6.8"/><path d="M16.2 16.2L20.5 20.5"/></svg>`,
    gear: (size = 18) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3.2"/><path d="M12 2.8V5M12 19V21.2M4.8 6.8L6.4 8.2M17.6 15.8L19.2 17.2M2.8 12H5M19 12H21.2M4.8 17.2L6.4 15.8M17.6 8.2L19.2 6.8"/></svg>`,
    split: (size = 17) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><rect x="3.5" y="4.5" width="17" height="15" rx="3"/><path d="M9.5 4.5V19.5"/></svg>`,
    back: (size = 17) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M15 5.5L8.5 12L15 18.5"/></svg>`,
    share: (size = 16) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M12 15V4.5"/><path d="M7.5 8.5L12 4L16.5 8.5"/><path d="M5 13V19A1.5 1.5 0 0 0 6.5 20.5H17.5A1.5 1.5 0 0 0 19 19V13"/></svg>`,
    more: (size = 16) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="currentColor"><circle cx="6" cy="12" r="1.7"/><circle cx="12" cy="12" r="1.7"/><circle cx="18" cy="12" r="1.7"/></svg>`,
    close: (size = 13) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M6 6L18 18M18 6L6 18"/></svg>`,
    smile: (size = 18) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round"><circle cx="12" cy="12" r="8.8"/><circle cx="9.2" cy="10" r="0.9" fill="currentColor"/><circle cx="14.8" cy="10" r="0.9" fill="currentColor"/><path d="M8.5 14.2C9.5 16 14.5 16 15.5 14.2"/></svg>`,
    chevDown: (size = 16) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6.5 9.5L12 15L17.5 9.5"/></svg>`
  };

  const FEED_ITEMS = [
    {
      id: 'ans-1',
      author: '陈致远',
      initial: '陈',
      color: '#2B6CB0',
      headline: '存储系统架构师 · 写过几套 LSM-Tree 引擎',
      title: '为什么现代数据库都在从 B+ 树转向 LSM-Tree，而在读密集场景又把缓存做回树结构？',
      excerpt: '本质是把随机写转化为顺序追加写，把写放大留在后台 Compaction；但在 NVMe ZNS 时代，混合索引与自适应缓冲池正在重划边界…',
      votes: '2.4k',
      comments: '312',
      thumb: '🗄️',
      thumbBg: '#DDE3E6',
      question: '为什么现代数据库都在从 B+ 树转向 LSM-Tree，而在读密集场景又把缓存做回树结构？',
      stats: '248 个回答 · 4,820 个关注',
      ip: '北京',
      updated: '编辑于 2026-11-18 20:42',
      paragraphs: [
        '写放大的物理根源并不神秘：B+ 树在页内就地更新，只要一条记录跨过页边界或改了索引键，就意味着一次 16KB 整页脏写与对应的双写缓冲刷盘。',
        'LSM-Tree 则把「寻找位置」延后到后台 Compaction，先让 MemTable 接住所有突发写入，再通过 WAL 顺序追加确保持久性。在机械盘乃至普通 QLC/TLC SSD 上，这个权衡几乎是压倒性的。',
        '但真正在生产环境跑过高并发点查就知道，布隆过滤器只能挡住「不存在的 key」，对于长尾热点与范围扫描，多层 SSTable 的读放大依然会把延迟拖进毛刺区间。',
      ],
      quote: '存储引擎从来不是选出「绝对更好的数据结构」，而是在写放大、读放大、空间放大这个不可能三角里，挑出最贴合当下介质成本曲线的那个顶点。',
      linkCard: {
        kicker: '知乎专栏 · 硬件与系统手记',
        title: 'NVMe SSD 的内部 FTL 垃圾回收与数据库写放大叠加效应实测',
        meta: '8.6 万阅读 · 1,240 赞同'
      }
    },
    {
      id: 'ans-2',
      author: '林书桓',
      initial: '林',
      color: '#0E9A70',
      headline: '消费电子工业设计观察者',
      title: 'iPad mini 这种 8 寸级平板为什么长期被称为「最强阅读器」，它最舒服的排版边界在哪里？',
      excerpt: '单手握持与双栏横屏刚好卡在便携和信息密度的交叉点：326 ppi 下 580~620pt 的栏宽几乎等同于文库本开本…',
      votes: '1.8k',
      comments: '194',
      thumb: '📖',
      thumbBg: '#E9E4DA',
      question: 'iPad mini 这种 8 寸级平板为什么长期被称为「最强阅读器」？',
      stats: '132 个回答 · 2,190 个关注',
      ip: '上海',
      updated: '发布于 2026-11-16 11:15',
      paragraphs: [
        '拿过 13 寸 iPad Pro 在床上看长文的人都会明白：大屏解决的是多窗口生产力，而 8.3 寸解决的是「愿意随时随地拿起来读完五千字」。',
        '把横屏 1158pt 拆成图标导航轨（80pt）、列表流（376pt）和居中 600pt 行宽的正文区，既不用在列表和文章间反复 push/pop 跳转，也不会让一行文字被拉伸到三十多个汉字破坏视线回扫节奏。',
        '当需要集中看评论时，把左栏列表收起、让出 400pt 常驻评论侧栏，正文依然保住接近 600pt 的舒适阅读区，这是手机端遮罩弹窗做不到的阅读连续性。'
      ],
      quote: '好的大屏阅读体验不是把手机字号等比放大，而是让「挑选、精读、看讨论」三件事在同一块玻璃上丝滑切换舞台。',
      linkCard: {
        kicker: '知乎回答 · 排版与交互',
        title: '中文长文排版：为什么 28~34 字/行 与 1.75 倍行高是黄金区间？',
        meta: '3,410 赞同 · 420 收藏'
      }
    },
    {
      id: 'ans-3',
      author: '周牧之',
      initial: '周',
      color: '#7B61FF',
      headline: '跨境电网与储能研究',
      title: '日本储能电站这两年的实际度电收益拆解：容量市场、需给调整市场与现货套利的真实占比',
      excerpt: '如果只按理想价差测算 IRR 很容易高估实际现金流，真正决定项目成败的是 3 小时级与 1 小时级响应的弃电惩罚规则…',
      votes: '964',
      comments: '87',
      thumb: '⚡',
      thumbBg: '#E2E0E8',
      question: '日本储能电站这两年的实际度电收益拆解：真实占比如何？',
      stats: '41 个回答 · 890 个关注',
      ip: '东京',
      updated: '编辑于 2026-11-19 09:20',
      paragraphs: [
        '过去一年看到很多财务模型把 JEPX 日内峰谷价差直接乘以循环次数，得出税前 15% 以上的乐观 IRR。但在真实调度里，一次调频和二次调频的预留电量会直接锁死可用仓位。',
        '容量市场的中标价格看似稳定，但扣减掉实际出力考核系数后，对现金流的贡献大概只占三成左右；真正的弹性来自需给调整市场的快速响应档位。'
      ],
      quote: '脱离电网接入排队周期和出力考核扣罚去谈储能 IRR，和只算股息率不看派息可持续性是一样的。',
      linkCard: {
        kicker: '知乎想法 · 能源观察',
        title: '九州地区午间光伏负电价天数突破记录背后的系统约束',
        meta: '580 赞同 · 92 条评论'
      }
    },
    {
      id: 'ans-4',
      author: '许诺',
      initial: '许',
      color: '#C77700',
      headline: 'SwiftUI / UIKit 工程师',
      title: 'iOS 应用往 iPadOS 迁移时，哪些「手机直觉」会让大屏变得难用？',
      excerpt: '全宽拉伸的行长、无休止的全屏 Push 返回、覆盖全屏的评论 Sheet，以及忽略 1/2 分屏时的宽度突变…',
      votes: '742',
      comments: '63',
      thumb: '📱',
      thumbBg: '#E4E6DD',
      question: 'iOS 应用往 iPadOS 迁移时，哪些「手机直觉」会让大屏变得难用？',
      stats: '64 个回答 · 1,105 个关注',
      ip: '杭州',
      updated: '发布于 2026-11-12 18:05',
      paragraphs: [
        '第一坑就是把 `NavigationStack` 整屏 push 直接搬到横屏上，结果用户点开一篇文章整块屏幕白花花铺满，想换下一条必须再滑回来。',
        '第二坑是只用 `horizontalSizeClass` 区分手机和平板。在 iPad mini 1/2 分屏下窗口宽度是 574pt，或者用户竖屏握持时只有 756pt——按实测可用宽度分三档断点才最稳。'
      ],
      quote: '不要把 iPad 当成放大版 iPhone，也不要机械复制三栏 Mac 桌面。',
      linkCard: null
    }
  ];

  const COMMENTS_SAMPLE = [
    {
      author: '张无忌', initial: '张', color: '#1E8FA5', badge: '作者赞过',
      text: 'ZNS SSD 搭配分代 Compaction 的那篇实测我去年看过，最震撼的是关闭设备端 GC 之后 P99 尾延迟直接掉了一个数量级：详见 <a class="comment-link" href="#">zhihu.com/p/68421094</a>',
      reply: '<b>陈致远（作者）：</b>对，硬件和软件只做一层垃圾回收，效率立刻差出很多。',
      meta: '11-18 · IP 属地 上海', likes: 128
    },
    {
      author: 'kestrel', initial: 'K', color: '#7B61FF', badge: '',
      text: '这个观点太扎心了，很多团队上来就写「全面拥抱 LSM」，结果线上全是热点 Key 覆盖写和 range scan，最后还得自己维护一层 B-Tree 缓存。',
      sticker: '[比心]',
      reply: null,
      meta: '11-18 · IP 属地 广东', likes: 64
    },
    {
      author: 'Momo', initial: 'M', color: '#D97706', badge: '',
      text: '知读在 iPad 上这样把评论放右侧边栏太舒服了，看长回答再也不用点一下弹窗挡住正文来回切换。',
      reply: '<b>林书桓：</b>确实，尤其遇到答主贴了对比数据时，边看正文边翻高赞补充体验好太多。',
      meta: '11-19 · IP 属地 日本', likes: 49
    }
  ];

  function renderAvatar(initial, color, size = 24) {
    const fs = Math.round(size * 0.44);
    return `<div class="avatar" style="width:${size}px;height:${size}px;background:${color};font-size:${fs}px">${initial}</div>`;
  }

  function renderFeedRow(item, opts = {}) {
    const selectedClass = opts.selected ? 'is-selected' : '';
    const interactiveAttr = opts.interactive ? `data-interactive="card" data-item-id="${item.id}"` : '';
    return `
      <div class="feed-row ${selectedClass}" ${interactiveAttr}>
        <div class="author-row">
          ${renderAvatar(item.initial, item.color, 24)}
          <span class="author-name">${item.author}</span>
          <span class="author-headline">${item.headline}</span>
        </div>
        <div class="row-main">
          <div class="row-copy">
            <h4 class="row-title">${item.title}</h4>
            <p class="row-excerpt">${item.excerpt}</p>
          </div>
          ${item.thumb ? `<div class="row-thumb" style="background:${item.thumbBg}">${item.thumb}</div>` : ''}
        </div>
        <div class="row-footer">
          <span class="vote-capsule">${SVG.up(10, true)} ${item.votes}</span>
          <span class="comment-count">${SVG.comment(13)} ${item.comments}</span>
          <span class="row-more">···</span>
        </div>
      </div>
    `;
  }

  function renderReaderPane(item, opts = {}) {
    const isPad = !!opts.isPad;
    const fontSize = opts.fontSize || (isPad ? 17 : 15);
    const lineHeight = opts.lineHeight || (isPad ? 1.8 : 1.75);
    const measure = opts.measure || (isPad ? 600 : 393);
    const commentsActive = !!opts.commentsActive;
    const focusMode = !!opts.focusMode;
    const showAa = !!opts.showAa;
    const widthMode = opts.widthMode || 'standard';
    const interactive = !!opts.interactive;
    const showSidebarBtn = isPad && !opts.hideSidebarBtn;

    const topLeftBtn = showSidebarBtn
      ? `<button type="button" class="reader-icon-btn ${focusMode ? 'is-active' : ''}" ${interactive ? 'data-action="toggle-focus"' : ''} title="${focusMode ? '显示列表' : '沉浸阅读'}">${SVG.split(17)}</button>`
      : `<button type="button" class="reader-icon-btn">${SVG.back(17)}</button>`;

    const linkCardHTML = item.linkCard ? `
      <div class="link-card">
        <div class="link-card-copy">
          <div class="link-card-kicker">${item.linkCard.kicker}</div>
          <div class="link-card-title">${item.linkCard.title}</div>
          <div class="link-card-meta">${item.linkCard.meta}</div>
        </div>
        <div class="link-card-thumb">知</div>
      </div>` : '';

    const popoverHTML = showAa ? `
      <div class="aa-popover" data-stop-pan="true">
        <div class="aa-row">
          <span class="aa-label">背景</span>
          <div class="aa-opts">
            <button type="button" class="aa-chip" data-pop-theme="white" data-mode="light"><i class="swatch-dot" style="background:#FFFFFF;border-color:#D6D6D6"></i>白</button>
            <button type="button" class="aa-chip" data-pop-theme="sepia" data-mode="light"><i class="swatch-dot" style="background:#F4ECDD;border-color:#DDD0BA"></i>米</button>
            <button type="button" class="aa-chip" data-pop-theme="black" data-mode="dark"><i class="swatch-dot" style="background:#111317;border-color:#3A3F47"></i>黑</button>
            <button type="button" class="aa-chip" data-pop-theme="gray" data-mode="dark"><i class="swatch-dot" style="background:#3A3A3C;border-color:#545457"></i>灰</button>
          </div>
        </div>
        <div class="aa-row">
          <span class="aa-label">字号</span>
          <div class="aa-stepper">
            <button type="button" data-action="font-dec">A-</button>
            <span>${fontSize}</span>
            <button type="button" data-action="font-inc">A+</button>
          </div>
        </div>
        <div class="aa-row">
          <span class="aa-label">字体</span>
          <div class="aa-opts">
            <button type="button" class="aa-chip is-selected" style="font-family:var(--font-song)">宋体</button>
            <button type="button" class="aa-chip">系统</button>
            <button type="button" class="aa-chip">楷体</button>
          </div>
        </div>
        <div class="aa-row">
          <span class="aa-label">行距</span>
          <div class="aa-opts">
            <button type="button" class="aa-chip">紧凑</button>
            <button type="button" class="aa-chip is-selected">标准</button>
            <button type="button" class="aa-chip">宽松</button>
          </div>
        </div>
        ${isPad ? `
        <div class="aa-row">
          <span class="aa-label">页宽</span>
          <div class="aa-opts">
            <button type="button" class="aa-chip ${widthMode === 'standard' ? 'is-selected' : ''}" data-action="width-standard">适中 600</button>
            <button type="button" class="aa-chip ${widthMode === 'wide' ? 'is-selected' : ''}" data-action="width-wide">宽 680</button>
          </div>
        </div>` : ''}
      </div>` : '';

    return `
      <div class="reader-pane">
        <div class="reader-topbar">
          ${topLeftBtn}
          <div class="reader-author-chip">
            <span class="progress-ring"><span class="progress-ring-inner" style="background:${item.color}">${item.initial}</span></span>
            <span>${item.author}</span>
          </div>
          <div style="flex:1"></div>
          <button type="button" class="reader-icon-btn ${showAa ? 'is-active' : ''}" ${interactive ? 'data-action="toggle-aa"' : ''} style="font-weight:700;font-size:14px">Aa</button>
          <button type="button" class="reader-icon-btn">${SVG.share(16)}</button>
          <button type="button" class="reader-icon-btn">${SVG.more(16)}</button>
        </div>
        ${popoverHTML}
        <div class="reader-scroll">
          <div class="reader-measure" style="max-width:${measure}px">
            <h1 class="reader-q-title" style="font-size:${fontSize + 4}px">${item.question}</h1>
            <div class="reader-q-stats">${item.stats} ›</div>
            <div class="reader-byline">
              <div class="reader-byline-left">
                ${renderAvatar(item.initial, item.color, 34)}
                <div>
                  <div style="font-size:14px;font-weight:600;color:var(--rd-text)">${item.author}</div>
                  <div style="font-size:12px;color:var(--rd-secondary)">${item.headline}</div>
                </div>
              </div>
              <button type="button" class="reader-follow-btn">+ 关注</button>
            </div>
            <div class="reader-body" style="font-size:${fontSize}px;line-height:${lineHeight}">
              ${item.paragraphs.map((p) => `<p>${p}</p>`).join('')}
              <blockquote><p>${item.quote}</p></blockquote>
              ${linkCardHTML}
              <p style="font-family:var(--font-sans);font-size:12px;color:var(--rd-secondary);margin-top:16px">${item.updated} · IP 属地 ${item.ip}</p>
            </div>
          </div>
        </div>
        <div class="reader-bottom-dock">
          <div class="reader-action-capsule" data-stop-pan="true">
            <div class="capsule-author">
              ${renderAvatar(item.initial, item.color, 30)}
              <span>${item.author}</span>
              <span class="capsule-follow">+ 关注</span>
            </div>
            <div class="capsule-spacer"></div>
            <button type="button" class="capsule-act is-voted">${SVG.up(15, true)}<span>${item.votes}</span></button>
            <button type="button" class="capsule-act">${SVG.down(15)}</button>
            <button type="button" class="capsule-act is-star">${SVG.star(15, true)}<span>186</span></button>
            <button type="button" class="capsule-act ${commentsActive ? 'is-active-pane' : ''}" ${interactive ? 'data-action="toggle-comments"' : ''}>${SVG.comment(15)}<span>${item.comments}</span></button>
          </div>
          <button type="button" class="next-answer-fab" ${interactive ? 'data-action="next-answer"' : ''} title="下一个回答">${SVG.chevDown(17)}</button>
        </div>
      </div>
    `;
  }

  function renderCommentsPane(item, opts = {}) {
    const interactive = !!opts.interactive;
    return `
      <div class="ipad-comments-pane" data-stop-pan="true">
        <div class="comments-head">
          <div class="comments-title-row">
            <div class="comments-title-left">
              <strong>评论</strong>
              <span>${item.comments}</span>
            </div>
            <button type="button" class="comments-close" ${interactive ? 'data-action="close-comments"' : ''} aria-label="关闭评论">${SVG.close(12)}</button>
          </div>
          <div class="seg-pill">
            <span class="is-active">最热</span>
            <span>最新</span>
          </div>
        </div>
        <div class="comments-list">
          ${COMMENTS_SAMPLE.map((c) => `
            <div class="comment-item">
              ${renderAvatar(c.initial, c.color, 28)}
              <div class="comment-body">
                <div class="comment-user">
                  <div><strong>${c.author}</strong>${c.badge ? `<span class="comment-badge">${c.badge}</span>` : ''}</div>
                  <span style="font-size:11.5px;color:var(--zr-tertiary);display:inline-flex;align-items:center;gap:3px">${SVG.up(11, false)} ${c.likes}</span>
                </div>
                <div class="comment-text">${c.text}</div>
                ${c.sticker ? `<div style="display:inline-flex;align-items:center;gap:4px;padding:3px 8px;border-radius:8px;background:var(--zr-chip);font-size:12px;margin-bottom:4px">🩵 ${c.sticker}</div>` : ''}
                ${c.reply ? `<div class="comment-reply-box">${c.reply}</div>` : ''}
                <div class="comment-meta">${c.meta}</div>
              </div>
            </div>
          `).join('')}
        </div>
        <div class="comments-writebar">
          <div class="writebar-pill">
            <span>友善地说点什么…</span>
            ${SVG.smile(18)}
          </div>
        </div>
      </div>
    `;
  }

  function renderRail(activeTab = 'home') {
    const items = [
      { id: 'home', label: '首页', icon: SVG.house(22, activeTab === 'home') },
      { id: 'collections', label: '收藏', icon: SVG.star(22, activeTab === 'collections') },
      { id: 'history', label: '历史', icon: SVG.clock(22) },
      { id: 'account', label: '我的', icon: SVG.person(22, activeTab === 'account'), dot: true },
    ];
    return `
      <nav class="ipad-rail" aria-label="主导航">
        <div class="rail-mark">知</div>
        ${items.map((it) => `
          <button type="button" class="rail-btn ${activeTab === it.id ? 'is-active' : ''}">
            ${it.icon}
            <span>${it.label}</span>
            ${it.dot ? '<i class="rail-dot"></i>' : ''}
          </button>
        `).join('')}
        <div class="rail-spacer"></div>
        <button type="button" class="rail-btn ${activeTab === 'search' ? 'is-active' : ''}">${SVG.search(22)}<span>搜索</span></button>
        <button type="button" class="rail-btn">${SVG.gear(22)}<span>设置</span></button>
      </nav>
    `;
  }

  function renderPhoneTabBar(active = 'home') {
    const tabs = [
      { id: 'home', label: '首页', icon: SVG.house(20, active === 'home') },
      { id: 'collections', label: '收藏', icon: SVG.star(20, active === 'collections') },
      { id: 'history', label: '历史', icon: SVG.clock(20) },
      { id: 'account', label: '我的', icon: SVG.person(20, active === 'account'), dot: true },
    ];
    return `
      <nav class="ios-tab-bar">
        ${tabs.map((t) => `
          <div class="tab-item ${active === t.id ? 'is-active' : ''}">
            <div style="position:relative">${t.icon}${t.dot ? '<i class="tab-dot"></i>' : ''}</div>
            <span>${t.label}</span>
          </div>
        `).join('')}
      </nav>
    `;
  }

  function renderPhoneStatus() {
    return `
      <div class="status-bar phone">
        <span>14:51</span>
        <div class="status-pill"></div>
        <div class="status-right"><span>5G</span><span>100%</span></div>
      </div>
    `;
  }

  function renderPadStatus(compact = false) {
    return `
      <div class="status-bar" style="${compact ? 'padding:0 14px' : ''}">
        <span>14:51 · 周六 12月12日</span>
        <div class="status-right"><span>Wi-Fi</span><span>94%</span></div>
      </div>
    `;
  }

  const IOS_ARTBOARDS = [
    {
      id: 'ios-home',
      section: '01 · iOS 基线参考（iPhone 393 × 852 pt）',
      title: 'iOS · 首页（推荐）',
      width: 393,
      height: 852,
      deviceClass: 'device-phone',
      spec: {
        device: 'iPhone 17 (393 × 852 pt)',
        breakpoint: 'compact (单栏基准)',
        columns: '393pt 全宽单栏 + 78pt 底部 Tab Bar',
        notes: [
          '顶部频道切换使用宋体字号层级（选中 19pt 粗体，未选 15pt 常规），右侧直达搜索。',
          '卡片点击标题/摘要/空白区直接 Push 阅读器；点击头像与昵称进入答主主页。',
          '「我的」Tab 右上角蓝色微点提示未读消息，保持克制不红点轰炸。'
        ],
        tokens: ['Palette.background', 'Typo.channel', 'Typo.rowTitle', 'VoteCapsule']
      },
      render: () => `
        <div class="app-screen">
          ${renderPhoneStatus()}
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
            ${FEED_ITEMS.map((item) => renderFeedRow(item)).join('')}
          </div>
          ${renderPhoneTabBar('home')}
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ios-reader',
      section: '01 · iOS 基线参考（iPhone 393 × 852 pt）',
      title: 'iOS · 阅读器（含链接卡片与停靠底栏）',
      width: 393,
      height: 852,
      deviceClass: 'device-phone',
      spec: {
        device: 'iPhone 17 (393 × 852 pt)',
        breakpoint: 'compact (全屏阅读)',
        columns: '393pt 正文（18pt 左右内边距）',
        notes: [
          '顶栏仅保留返回、作者进度环胶囊、Aa、分享、更多，去掉旧版多余进度横线。',
          '正文内嵌知乎链接卡片直接展示摘录与数据（ReaderLinkCardView）。',
          '底部单一 Liquid Glass 悬浮操作胶囊 + 圆形「下一个回答」，评论在 iPhone 上以 .large Sheet 弹出。'
        ],
        tokens: ['ReaderTheme', 'ReaderTopBar', 'ReaderFloatingBar', 'ReaderLinkCardView']
      },
      render: () => `
        <div class="app-screen" style="background:var(--rd-bg)">
          ${renderPhoneStatus()}
          <div style="flex:1;min-height:0">${renderReaderPane(FEED_ITEMS[0], { isPad: false, fontSize: 15, lineHeight: 1.75, measure: 357 })}</div>
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ios-collections',
      section: '01 · iOS 基线参考（iPhone 393 × 852 pt）',
      title: 'iOS · 收藏',
      width: 393,
      height: 852,
      deviceClass: 'device-phone',
      spec: {
        device: 'iPhone 17 (393 × 852 pt)',
        breakpoint: 'compact',
        columns: '默认夹置顶卡片 + 2 列封面网格 + 最近收藏',
        notes: [
          '双下划线二级 Tab（我创建的 / 我关注的）切换清晰。',
          '单列内需要点进收藏夹后返回才能切下一个，这是 iPad 双栏重点消除的来回跳转成本。'
        ],
        tokens: ['CollectionsView', 'CollectionHeroCard', 'UnderlineTabs']
      },
      render: () => `
        <div class="app-screen">
          ${renderPhoneStatus()}
          <div class="lib-header">
            <div><h2>收藏</h2><span class="lib-caption">6 个收藏夹 · 248 条内容</span></div>
            <span>${SVG.search(17)}</span>
          </div>
          <div class="underline-tabs">
            <span class="u-tab is-active">我创建的</span>
            <span class="u-tab">我关注的</span>
          </div>
          <div class="hairline-h"></div>
          <div class="feed-scroll" style="padding-bottom:16px">
            <div class="hero-card">
              <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:8px">
                <strong style="font-size:15px">默认收藏夹</strong>
                <span style="font-size:11.5px;color:var(--zr-secondary)">126 条 ›</span>
              </div>
              <div style="font-size:12.5px;color:var(--zr-secondary);line-height:1.5">最近 · 为什么现代数据库都在从 B+ 树转向 LSM-Tree…</div>
            </div>
            <div style="padding:4px 16px 8px;font-size:12px;color:var(--zr-secondary);display:flex;justify-content:space-between">
              <span>收藏夹 · 5</span><span>按更新排序 ⌄</span>
            </div>
            <div class="folder-grid">
              <div class="folder-card"><strong style="font-size:13.5px;display:block;margin-bottom:4px">系统架构手记</strong><span style="font-size:11.5px;color:var(--zr-secondary)">42 条</span></div>
              <div class="folder-card"><strong style="font-size:13.5px;display:block;margin-bottom:4px">日本能源与产业</strong><span style="font-size:11.5px;color:var(--zr-secondary)">29 条</span></div>
              <div class="folder-card"><strong style="font-size:13.5px;display:block;margin-bottom:4px">SwiftUI 细节打磨</strong><span style="font-size:11.5px;color:var(--zr-secondary)">31 条</span></div>
              <div class="folder-card"><strong style="font-size:13.5px;display:block;margin-bottom:4px">长期投资备忘</strong><span style="font-size:11.5px;color:var(--zr-secondary)">20 条</span></div>
            </div>
          </div>
          ${renderPhoneTabBar('collections')}
          <div class="home-indicator"></div>
        </div>
      `
    },
    {
      id: 'ios-account',
      section: '01 · iOS 基线参考（iPhone 393 × 852 pt）',
      title: 'iOS · 我的',
      width: 393,
      height: 852,
      deviceClass: 'device-phone',
      spec: {
        device: 'iPhone 17 (393 × 852 pt)',
        breakpoint: 'compact',
        columns: '封面头图 + 个人资料 + 消息卡片 + 我关注的',
        notes: [
          '外观、字体、屏蔽规则、缓存等低频设置统一收入右上角齿轮按钮，页面极其清爽。',
          '「消息」卡片顶部展示 4 类互动通知角标与最新私信入口。'
        ],
        tokens: ['AccountView', 'MeProfileBlock', 'MeMessagesCard', 'MeFollowingCard']
      },
      render: () => `
        <div class="app-screen" style="background:var(--zr-grouped)">
          <div class="me-cover">
            <div class="status-bar phone" style="color:#FFFFFF"><span>14:51</span><div class="status-pill"></div><div class="status-right"><span>5G</span></div></div>
            <div style="position:absolute;right:14px;top:52px;width:36px;height:36px;border-radius:50%;background:rgba(255,255,255,0.22);backdrop-filter:blur(10px);color:#FFF;display:flex;align-items:center;justify-content:center">${SVG.gear(17)}</div>
          </div>
          <div style="padding:0 16px;margin-top:-32px;position:relative;z-index:2;display:flex;align-items:flex-end;gap:12px;margin-bottom:12px">
            <div style="padding:3px;border-radius:50%;background:var(--zr-grouped)">${renderAvatar('潘', '#056DE8', 62)}</div>
            <div style="padding-bottom:4px">
              <div style="font-family:var(--font-song);font-size:19px;font-weight:700">知读读者</div>
              <div style="font-size:12px;color:var(--zr-secondary)">IP 属地 东京</div>
            </div>
          </div>
          <div style="padding:0 16px 12px;font-size:12.5px;color:var(--zr-secondary);display:flex;gap:8px">
            <span><strong style="color:var(--zr-ink)">84</strong> 关注</span>·
            <span><strong style="color:var(--zr-ink)">19</strong> 关注者</span>·
            <span><strong style="color:var(--zr-ink)">1,420</strong> 获赞</span>
          </div>
          <div class="me-card">
            <div style="display:flex;justify-content:space-between;align-items:center">
              <strong style="font-size:14.5px">消息</strong>
              <span style="font-size:12px;color:var(--zr-blue)">全部已读</span>
            </div>
            <div class="me-tiles">
              <div class="me-tile"><span class="me-tile-badge">3</span><div style="font-size:15px">💬</div><div style="font-size:11px;margin-top:3px">评论</div></div>
              <div class="me-tile"><span class="me-tile-badge">5</span><div style="font-size:15px">▲</div><div style="font-size:11px;margin-top:3px">赞同</div></div>
              <div class="me-tile"><div style="font-size:15px">☆</div><div style="font-size:11px;margin-top:3px">收藏</div></div>
              <div class="me-tile"><div style="font-size:15px">👤</div><div style="font-size:11px;margin-top:3px">新增关注</div></div>
            </div>
          </div>
          <div class="me-card">
            <strong style="font-size:14.5px;display:block;margin-bottom:8px">我关注的</strong>
            <div style="display:flex;justify-content:space-between;font-size:13px;padding:6px 0;border-bottom:0.5px solid var(--zr-hairline)"><span>用户</span><span style="color:var(--zr-secondary)">84 ›</span></div>
            <div style="display:flex;justify-content:space-between;font-size:13px;padding:6px 0;border-bottom:0.5px solid var(--zr-hairline)"><span>问题</span><span style="color:var(--zr-secondary)">36 ›</span></div>
            <div style="display:flex;justify-content:space-between;font-size:13px;padding:6px 0"><span>收藏夹</span><span style="color:var(--zr-secondary)">12 ›</span></div>
          </div>
          <div style="flex:1"></div>
          ${renderPhoneTabBar('account')}
          <div class="home-indicator"></div>
        </div>
      `
    }
  ];

  window.ZhiDesignKit = {
    SVG,
    FEED_ITEMS,
    COMMENTS_SAMPLE,
    renderAvatar,
    renderFeedRow,
    renderReaderPane,
    renderCommentsPane,
    renderRail,
    renderPhoneTabBar,
    renderPadStatus,
    IOS_ARTBOARDS
  };
})();
