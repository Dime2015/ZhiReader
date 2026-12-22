# 知读 ZhiReader

无广告、原生 SwiftUI 打造的知乎第三方 **iPhone & iPad** 客户端。基于 [Zhihu++](https://github.com/zly2006/zhihu-plus-plus) 的接口思路重新设计并实现，遵循 **GNU AGPL-3.0** 开源协议。

---

## 核心特性

### iPhone & iPad 原生双端体验
- **宽度驱动响应式布局**：根据实际窗口宽度实时切换三档布局（紧凑单栏 / iPad 竖屏居中阅读 / iPad 横屏双栏），完整支持 Split View、Slide Over 与台前调度。
- **双栏三态舞台（iPad 横屏）**：左侧 `80pt` 图标轨（顶部显示当前登录用户头像）搭配三态动态舞台——「浏览 + 阅读」「阅读 + 评论对照」「沉浸阅读」。
- **横竖屏状态不丢失**：采用持久化自适应容器与逻辑行锚点保护，旋转屏幕或调整分屏宽度时自动保留信息流滚动位置、已加载分页与导航栈。

### 直觉化手势与交互流转
- **全场景右滑返回与收起**：覆盖所有二级页面、弹窗表单、弹出层、iPad 右侧评论分栏及竖屏评论抽屉，并自动避让文本选区手柄、输入光标与可横向滚动的代码块/表格。
- **回答页左右滑对称流转**：
  - 全端回答页**左滑**直达评论（iPad 横屏右侧分栏 / 竖屏抽屉 / iPhone 弹窗）；
  - iPad 横屏右栏遵循「问题全部回答 ← 回答详情 → 评论分栏」空间模型，在回答根部**右滑**直接把右栏切到该问题全部回答而不打扰左侧信息流，在问题列表**左滑**对称回到刚才阅读的回答。
- **跟手弹簧动效与触感反馈**：全局统一的弹簧微交互与震动反馈，完整尊重系统「减弱动态效果」（Reduce Motion）设置。

### 沉浸阅读与排版
- **iPhone / iPad 独立排版**：分别持久化字号、字体、行距与 iPad 阅读页宽，互不覆盖。
- **护眼阅读主题**：浅色模式提供白 / 米，深色模式提供深灰 / 纯黑，顶部状态栏与底部安全区无缝铺色，阅读页顶栏采用无硬分割线的柔和渐变。
- **原生选字与导出**：基于 TextKit 实现跨段落流畅选字，支持复制纯文本 / Markdown、导出分页长图与全文搜索。
- **微信风格链接预览卡片**：回答、文章与想法内嵌的站内链接（回答 / 文章 / 问题 / 想法 / 专栏 / 话题 / 用户 / 日报）与外部网页均统一渲染为「标题 + 摘要 + 可选 64×64 缩略图 + 分割线来源栏」卡片；外链采用轻量流式抓取（最多 3 路并发、5s 超时、上限 128 KB、兼容 UTF-8 / GB18030、7 天本地缓存，并过滤内网地址与反爬挑战页）。

### 完整社区浏览与创作
- **首页四频道**：推荐、关注、热榜、知乎日报，支持下拉刷新、快照恢复、智能频次/时效滚动位置恢复（长期未访问主页自动静默回顶）及关注流完整摘要解析。
- **深度内容支持**：回答底部展示高赞前三条热评与无框渐变「下一篇回答」续读；支持想法转发、视频播放、图文表情与卡片解析，无法站内渲染的内容提供手动跳转知乎官方 App 兜底。
- **社区工具**：收藏夹管理、本机/云端历史记录、消息中心与私信、综合搜索、所见即所得写回答与草稿自动保存、关键词与用户屏蔽（支持一键撤销）。

### 低功耗与电源规范
- **后台零空转挂起**：进入后台或失活态立即暂停 `WKWebView` 媒体活动、定时任务与非必要渲染，合并防抖写盘并及时回收图像内存缓存。
- **严格屏幕防休眠策略**：默认完全遵循系统自动锁定；「阅读时保持屏幕常亮」开关默认关闭，即使开启也仅在前台活跃阅读页生效，切后台或离开阅读页时在主线程同步释放。

---

## 界面设计参考

仓库内置了一份完全脱敏的交互式设计画板：[design/index.html](design/index.html)（不含任何真实账号信息、私有收藏或个人截图），可直接用浏览器打开查看 iPhone 与 iPad 横屏 / 竖屏 / 分屏的全部界面状态与设计规范。

---

## 技术栈与目录结构

- **技术栈**：Swift 5、SwiftUI、TextKit / UIKit 交互桥接、`URLSession` 直连知乎官方接口、XcodeGen
- **最低系统**：iOS / iPadOS 18.0
- **目录概览**：
  - `ZhiReader/App/`：应用入口、iPad 自适应外壳、全场景手势与防冲突协调器
  - `ZhiReader/Core/`：数据模型、会话与钥匙串管理、排版设置、滚动与状态恢复、防休眠协调器
  - `ZhiReader/Networking/`：网络请求、签名、数据映射与本地服务实现
  - `ZhiReader/Design/`：色彩/字体 Token、响应式布局度量、动效、富文本组件
  - `ZhiReader/Features/`：首页、阅读器、评论、想法、问题、专栏、话题、用户、收藏、历史、消息、搜索、写回答、登录、设置
  - `ZhiReaderTests/`：核心逻辑、解析、能效、手势与状态恢复单元测试（331 项）
  - `design/`：脱敏设计画板与 iPad 适配架构说明
  - `tools/`：图标与想法水印生成脚本

---

## 本地编译与安装

### 环境要求
- macOS 与 **Xcode 16+**（iOS / iPadOS 18 SDK 或更高）
- 可选：[XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`，仅在修改 `project.yml` 后需要）

### 配置个人签名
为避免个人证书信息误提交到仓库，工程默认已将 `DEVELOPMENT_TEAM` 留空，Bundle ID 设为占位值 `com.example.zhireader`。

- **方式一：在 Xcode 中打开**
  1. 双击打开 `ZhiReader.xcodeproj`；
  2. 在 `ZhiReader` 与 `ZhiReaderTests` Target 的 **Signing & Capabilities** 中选择你的 **Team**，并将 **Bundle Identifier** 改为你自己的唯一标识；
  3. 选择模拟器或已信任的真机运行。

- **方式二：使用命令行参数覆盖签名（推荐，不改动工程文件）**
  ```bash
  xcodebuild build \
    -project ZhiReader.xcodeproj \
    -scheme ZhiReader \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -derivedDataPath build/dd \
    DEVELOPMENT_TEAM="<你的 Team ID>" \
    PRODUCT_BUNDLE_IDENTIFIER="<你的 Bundle ID>"
  ```
  如使用手动描述文件签名，追加 `CODE_SIGN_STYLE=Manual`、`CODE_SIGN_IDENTITY="<证书名>"` 与 `PROVISIONING_PROFILE_SPECIFIER="<Profile UUID>"` 即可。

### 运行单元测试
```bash
xcodebuild test \
  -project ZhiReader.xcodeproj \
  -scheme ZhiReader \
  -destination 'platform=iOS Simulator,name=iPad mini (A20 Pro)' \
  -derivedDataPath build/dd \
  -parallel-testing-enabled NO
```

---

## 隐私与安全说明

- **本地直连**：App 直接与知乎官方接口通信，无任何自建中转服务器、统计 SDK 或广告追踪。
- **凭据存储**：登录 Cookie 仅存储在设备系统钥匙串（Keychain）中，退出登录时同步清理本机状态与缓存。
- **开源仓库卫生**：`.gitignore` 已屏蔽 `build/`、`Local.xcconfig`、`*.mobileprovision`、`*.p12`、`*.cer` 及日志产物，切勿将个人签名文件或抓包 Cookie 提交至版本库。

---

## 开源协议与致谢

- 本项目遵循 [GNU Affero General Public License v3.0](LICENSE)（AGPL-3.0）。
- 诚挚致谢开源项目 [Zhihu++](https://github.com/zly2006/zhihu-plus-plus) 提供的宝贵思路与参考。
- 本项目为非官方第三方客户端，与知乎无任何隶属或合作关系，仅限学习与个人研究使用。
