# 知读 ZhiReader — iPadOS 移植准备与架构方案（面向 iPad mini A20 Pro）

> **目标设备**：iPad mini (A20 Pro) (`iPad19,1` / `iPad19,2`) · 屏幕逻辑分辨率 **1158 × 756 pt @2x**（1512 × 2316 px, 326 ppi, P3）
> **基线提交**：`a7154a3b5ac3106ff2751501df1b0ec3d8414d0b`（`main` / `origin/main` / `Dime2015/iPad-app` 已对齐）
> **配套设计稿**：[design/index.html](./index.html)

---

## 0. 核心设计原则与硬约束

1. **iPhone 零回归**：iPhone 上仍严格运行既有 `MainTabView`、既有 `UserDefaults` 键名与现有手势交互，不做任何破坏性替换。
2. **以实际窗口宽度为单一真相源**：不用粗粒度的 `horizontalSizeClass` 一刀切，而是由窗口可用宽度驱动三档布局断点（`compact < 600pt`、`mediumPortrait 600–959pt`、`wideLandscape ≥ 960pt`），保证 iPad mini 竖屏（756pt）、横屏（1158pt）、1/2 分屏（574pt）与台前调度拖拽缩放都自然衔接。
3. **双栏舞台切换（Two-Pane Stage Shift）**：针对 8.3 寸横向 1158pt 的物理空间，拒绝三栏细条，采用三态互斥切换：
   - **Stage A · 浏览 + 阅读**：`80pt` 图标轨 + `376pt` 主列表 + `702pt` 阅读舞台（居中 `600pt` 黄金行宽）。
   - **Stage B · 阅读 + 评论对照**：点开评论后自动收起左侧列表，变为 `80pt` 图标轨 + `678pt` 正文阅读（居中 `580pt` 行宽）+ `400pt` 常驻右侧评论侧栏。
   - **Stage C · 沉浸阅读**：点击阅读器左上角 `◧` 隐藏图标轨与列表，整块 `1158pt` 纸面居中 `640pt` 阅读行宽。
4. **独立 iPad 排版配置**：通过 `pad.` 前缀持久化独立阅读/列表字号与阅读页宽，桌面/床头视距下默认 `17pt` 正文 + `1.8` 行高，完全不覆盖用户 iPhone 上的 `15pt` 设置。
5. **UI 自解释与既有边界**：遵循项目既有规范——不在 App 页面堆砌解释性文字；保持 `ReaderViewModel` 付费阅读授权判断与页内购买流程；构建统一沿用 `build/dd`。

---

## 1. 工程与构建配置（`project.yml`）

| 配置项 | 当前值（仅 iPhone） | Stage 2 目标值 | 说明 |
| --- | --- | --- | --- |
| `TARGETED_DEVICE_FAMILY` | `"1"` | `"1,2"` | 启用 iPhone + iPad Universal 构建 |
| `INFOPLIST_KEY_UISupportedInterfaceOrientations` | `UIInterfaceOrientationPortrait` | 保持 `UIInterfaceOrientationPortrait` | iPhone 继续锁定竖屏（零回归） |
| `INFOPLIST_KEY_UISupportedInterfaceOrientations~ipad` | （无） | `UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight` | iPad 支持全四向旋转 |
| `INFOPLIST_KEY_UIRequiresFullScreen` | （默认） | `NO` | 原生支持 Split View / Slide Over / 台前调度 |

修改 `project.yml` 后执行 `xcodegen generate` 重建 `ZhiReader.xcodeproj`，并核查 `ZhiReaderTests` 与 `PrivacyInfo.xcprivacy` 目标成员保持完整。

---

## 2. 响应式布局引擎（新建 `ZhiReader/Design/LayoutMetrics.swift`）

在根视图通过 `GeometryReader` 实时监听容器宽度并写入 `@Environment(\.layoutMetrics)`：

```swift
enum LayoutMode: Equatable, Sendable {
    case compact        // width < 600pt，或所有 iPhone
    case mediumPortrait // 600pt <= width < 960pt（iPad mini 竖屏 756pt）
    case wideLandscape  // width >= 960pt（iPad mini 横屏 1158pt）
}

struct LayoutMetrics: Equatable, Sendable {
    let mode: LayoutMode
    let containerWidth: CGFloat

    static let railWidth: CGFloat = 80
    static let masterListWidth: CGFloat = 376
    static let masterWideWidth: CGFloat = 400
    static let commentsPaneWidth: CGFloat = 400
    static let readingMeasureStandard: CGFloat = 600
    static let readingMeasureWide: CGFloat = 680
    static let readingMeasureComments: CGFloat = 580
    static let readingMeasureFocus: CGFloat = 640
    static let portraitContentMaxWidth: CGFloat = 640
    static let writeSheetSize = CGSize(width: 680, height: 640)
}
```

- **判断规则**：`UIDevice.current.userInterfaceIdiom == .phone` 恒为 `.compact`；iPad 上按 `containerWidth` 实时计算，分屏拖窄到 `574pt` 时立即切回 `.compact`。

---

## 3. 独立 iPad 排版与设置隔离（`ZhiReader/Core/Settings.swift`）

为 `AppSettings` 增加实例级 `storagePrefix` 参数（不破坏现有无参 `init(defaults:)` 单测接口）：

- **共享偏好（不加前缀，跨设备语义一致）**：`appearance`、`readerLightTheme`、`readerDarkTheme`、`showThumbnails`、`linkOpenMode`、`syncReadHistory`、`filter`。
- **iPad 独立排版键（前缀 `"pad."`，仅在 `padSettings` 实例启用）**：
  - `pad.readerFont`（默认 `.song`）
  - `pad.readerFontSize`（默认 `17.0`，可调范围 `14...24`）
  - `pad.readerLineSpacing`（默认 `1.8`；选项提供 `1.6 紧凑 / 1.8 标准 / 2.05 宽松` 或沿用三档并展示更宽行距）
  - `pad.readerColumnWidth`（新增 `PadReadingWidth`: `.standard` `600pt` / `.wide` `680pt`）
  - `pad.listTitleFont` / `pad.listTitleSize`（默认 `16.0`）
  - `pad.listBodyFont` / `pad.listBodySize`（默认 `13.5`）
- **注入方式**：`ZhiReaderApp` 在 `UIDevice.current.userInterfaceIdiom == .pad` 时注入 `AppSettings.padShared` 到 `.environment(settings)`；同时让 `Typo` 与 `CardStyle` 优先读取传入的 `AppSettings` 或按 `AppSettings.active` 解析，避免静态引用 `AppSettings.shared` 读到 iPhone 字号。

---

## 4. 自适应根壳与双栏舞台路由（`ZhiReaderApp.swift` + 新建 `ZhiReader/App/PadShellView.swift` + `ZhiReader/Core/Route.swift`）

### 4.1 根视图分流（零回归隔离）
`RootView` 在已登录分支下：
- iPhone（或 `layoutMetrics.mode == .compact`）：继续渲染原封不动的 `MainTabView()`（4 个 `TabStack` + 底部 `TabView`）。
- iPad `wideLandscape`（`≥ 960pt`）：渲染 `PadShellView()`。
- iPad `mediumPortrait`（`600–959pt`）：使用居中 `640pt` 最大栏宽的 `MainTabView`（或在 `AdaptiveRootView` 内保持与 `TabStack` 共享的 `PadStageCoordinator` 状态，旋转横竖屏时当前阅读条目不丢失！）。

### 4.2 双栏舞台协调器（`PadStageCoordinator`）
为每个一级栏目（`home`、`collections`、`history`、`account`）保存独立的：
- `selectedDetail: Route?`（右栏当前展示的目标路由，如 `.answer(id:)`、`.collection(id:title:)`、`.conversation(...)`）
- `detailPath: NavigationPath`（右栏内部的二次下钻栈，例如阅读中点击某人主页或话题，仍可在右栏内 Push/Pop）
- `stageMode: PadStageMode`（`.browseAndRead` / `.readAndComments` / `.focusRead`）

### 4.3 列表 → 右栏的统一路由契约
在 `Route.swift` 中新增环境动作 `@Environment(\.openDetail)`（与既有 `@Environment(\.pushRoute)` 并行）：
- **在 `HomeRowLink` / 列表行点击行为中**：
  - 当处于 `wideLandscape` 且存在 `openDetail` 时，点击内容卡片直接调用 `openDetail(route)`（并赋予左栏行 `isSelected` 高亮态：`Palette.blueTint.opacity(0.45)` + 左侧 `3pt` `Palette.blue` 指示线），而不整屏 Push。
  - 当处于 `compact` 或 `mediumPortrait` 时，保留原生 `NavigationLink(value: route)` Push。
  - 头像与作者名（`ProfileLink`）或问题跳转，在双栏模式下同样可更新右栏 `detailPath` 或打开目标页。

---

## 5. 逐组件迁移审计清单

| 文件 / 模块 | 现有 iPhone 实现 | Stage 2 iPadOS 改造要点 |
| --- | --- | --- |
| `ZhiReaderApp.swift` | 固定 `MainTabView`，`TabStack` 每个 Tab 独立 `NavigationStack` | 注入 `LayoutMetrics`；iPad 根据 `storagePrefix: "pad."` 初始化独立 `AppSettings`；横向/竖向旋转共享导航选中态 |
| `ZhiReader/App/SwipeBack.swift` | 对所在 `UINavigationController` 安装全屏右滑返回 | 当视图处于双栏右栏根节点（`detailPath.isEmpty`）时禁用 `SwipeBackController` 接管，避免右滑误伤 Split View 手势或拖拽文本 |
| `ZhiReader/App/SheetSwipeDismiss.swift` | 弹窗右滑关闭 | iPad 上系统表单Sheet支持点击遮罩关闭及 `presentationDetents`，仅在紧凑模式或显式启用时挂载 |
| `ZhiReader/Design/Theme.swift` & `Components.swift` | `Typo` 读取 `AppSettings.shared`；`FeedRow` 无选中态 | `Typo`/`CardStyle` 改为读 `AppSettings.active`；为 `HomeRowLink` 增加 `isSelected` 样式支持 |
| `ZhiReader/Features/Home/HomeView.swift` & `HomeShared.swift` | 顶栏 4 频道 + 右侧搜索按钮；`HomeRowLink` 仅用 `NavigationLink` | 图标轨已有快捷搜索时保留栏内搜索按钮或同步聚焦；`wideLandscape` 下 `HomeRowLink` 命中 `openDetail` 并记住各频道当前高亮 ID |
| `ZhiReader/Features/Reader/ReaderView.swift` | 顶栏 `<` 返回；底部悬浮胶囊；`Aa` 为 `.height(252)` Sheet；评论为 `.large` Sheet | 增加 `isEmbeddedInSplit: Bool`：顶栏左侧 `<` 变为舞台切换按钮 `sidebar.left`；`Aa` 改为 `.popover(isPresented: $showSettings)`；`wideLandscape` 下点「评论」调用外部回调切到 `Stage B`（右侧 `400pt` 评论侧栏），`mediumPortrait` 下从右侧滑出 `400pt` 浮层抽屉 |
| `ZhiReader/Features/Reader/ReaderToolbar.swift` & `ReaderActionBar.swift` | `ReaderTopBar` 固定返回箭头；`ReaderFloatingBar` 宽度无上限 | 阅读主体套 `maxWidth: readingMeasure` 居中容器；`ReaderFloatingBar` 加图标选中高亮态（评论侧栏打开时评论图标呈现蓝色高亮胶囊） |
| `ZhiReader/Features/Reader/ReaderSettingsSheet.swift` | 4 行固定高度适配 `252pt` Sheet | iPad `popover` 内固定 `width: 312`，追加「页宽（适中 600 / 宽 680）」一行，`字号`范围在 iPad 扩充为 `14...24` |
| `ZhiReader/Features/Comments/CommentsView.swift` | 自建 `NavigationStack` 并在头部分配关闭弹窗的 `dismiss()` | 增加 `isEmbedded: Bool` 与 `onClose: (() -> Void)?`：嵌入右侧栏时不挂 `.swipeRightToDismissSheet()`，顶部 `×` 触发 `onClose()` 收起评论侧栏；二级回复页仍在内部 `NavigationStack` Push/Pop |
| `ZhiReader/Features/Question/QuestionView.swift` | 单列滚动问题头 + 回答列表 | `wideLandscape` 下左栏固定 `388pt` 问题头与回答列表，点击回答在右栏打开并高亮对应回答 |
| `ZhiReader/Features/Collections/CollectionsView.swift` & `CollectionContentView.swift` | 两级 Push 跳转 | `wideLandscape` 下左侧 `400pt` 保留收藏夹网格（高亮当前夹），右侧 `678pt` 直接渲染 `CollectionContentView` |
| `ZhiReader/Features/History/HistoryView.swift` | 单列本机/云端历史列表 | `wideLandscape` 下左侧 `388pt` 历史列表，点击条目直接在右侧阅读器恢复进度；保留 `LocalHistoryStore` 与云端同步开关 |
| `ZhiReader/Features/Account/AccountView.swift` & `NotificationsView.swift` | 单列封面头图 + 消息/关注卡片 | `wideLandscape` 下左侧 `388pt` 账号与消息中心，点击通知分类或私信在右侧直接展开明细或对话；设置入口从图标轨左下角或右上齿轮以居中 Form Sheet (`540 × 680pt`) 打开 |
| `ZhiReader/Features/Search/SearchView.swift` | 全屏 Push 搜索页 | `wideLandscape` 下左侧 `400pt` 搜索与筛选，右侧 `678pt` 即时阅读选中结果 |
| `ZhiReader/Features/Write/WriteAnswerView.swift` | 全屏 Push 编辑器 | iPad 上以居中弹窗工作台（`680 × 640pt`）承载，避免超宽行距拉断输入视线 |

---

## 6. Stage 2 编码落地顺序与验证计划

### 6.1 分步实施顺序（待设计稿验收通过后启动）
1. **工程与基础层**：更新 `project.yml`（`"1,2"` + iPad 方向与多任务）、`xcodegen generate`；实现 `LayoutMetrics.swift`、`AppSettings` `pad.` 隔离支持；补充 `LayoutModeTests` 与 `PadSettingsTests`。
2. **双栏舞台壳与路由契约**：实现 `PadShellView`、`PadIconRail`、`PadStageCoordinator`、`openDetail` 路由及 `HomeRowLink` 高亮态。
3. **阅读器 + 评论对照核心闭环**：改造 `ReaderView`（嵌入式顶栏、黄金行宽、`.popover` `Aa`）、`CommentsView(isEmbedded:)`、以及 `Stage A ↔ Stage B ↔ Stage C` 平滑过渡动画。
4. **其余四大模块双栏适配**：依次接入 `QuestionView`、`CollectionsView`、`HistoryView`、`AccountView`/`NotificationsView`、`SearchView` 与 `WriteAnswerView` 居中弹窗，同时校验 `mediumPortrait`（756pt 竖屏）与 `compact`（574pt 1/2 分屏）。

### 6.2 验收门槛（真机装机前必须全部通过）
1. **单测全绿**：在共享派生目录 `build/dd` 跑通全部既有单测（276+ 项）及新增 iPad 布局/设置单测。
2. **iPad mini (A20 Pro) 模拟器全场景走查**：
   - 横屏 `1158 × 756 pt`：首页双栏、评论对照、沉浸阅读 + `Aa` Popover、问题双栏、收藏双栏、历史双栏、我的/消息双栏、搜索与写回答。
   - 竖屏 `756 × 1158 pt`：居中列表 + 阅读器右侧滑出评论抽屉。
   - 1/2 分屏降级（≤ 600pt）及深/浅外观、白/米/灰/黑阅读背景切换验证。
3. **iPhone 17 模拟器回归走查**：确认 iPhone 排版、字号、手势返回与原有体验 100% 不受影响。
4. **装机前停下验收**：上述全部验证完成并提交截图/结果后**暂停**，等待用户最终验收确认后再构建并安装到目标真机 iPad。
