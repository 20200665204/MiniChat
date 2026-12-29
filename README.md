<img src="Assets/MiniChat.png" width="96" alt="MiniChat 白底图标，六瓣交织图形采用 Gemini 风格的四色渐变">

# MiniChat

适用于 TrollStore 的低版本 iOS 现代 Web 应用容器。通过 [Reynard](https://github.com/minh-ton/reynard-browser) 和 Gecko 引擎，在 iOS 15 / iPadOS 16 上提供 **ChatGPT**、**Gemini**、**Antigravity**、**Google 云端硬盘** 与 **Google 相册** 的近原生体验。本项目与 OpenAI、Google、Mozilla 和 Reynard 作者没有隶属关系。图标中的标志用于说明支持的平台，相关商标归各自权利人所有。

[下载 MiniChat.tipa](https://github.com/20200665204/MiniChat/releases/latest/download/MiniChat.tipa) · [版本和 SHA-256](https://github.com/20200665204/MiniChat/releases/latest) · [构建状态](https://github.com/20200665204/MiniChat/actions)

### 安装与使用

- 面向 iPhone 13 mini（iOS 15.6.1）和 iPad mini 6（iPadOS 16.6）。这是实验构建，尚未完成这两款设备的真机验证。
- **0.26.110**（`shell 2.1.1`）移动端细节巡检与视觉融合优化：云端硬盘、相册与 Antigravity 非登录页切回正宗 Firefox Gecko 响应式 UA，配合同源 `USER_SHEET` 消除云端硬盘移动版灰色顶栏断层与 `⋮` 弹出菜单裁切；升级网页顶部首栏真实底色采样使原生顶栏与网页首栏零色差融合；默认开启全页面（含 SPA 内滚容器）上滑自动折叠顶栏；修复 Google 相册未登录跳转 `www.google.com/photos/about/` 拦截、历史侧栏搜索与悬浮胶囊软键盘避让、登录页左边缘右滑返回及下载列表现代化排版。
- **0.26.109**（`shell 2.1.0`）专注 UI 交互重构与大/小屏沉浸体验：
  - **可折叠沉浸顶栏与底色自适应**：顶栏支持一键收起或开启「滚动自动折叠」，折叠后贴边显示可拖拽吸附的半透明迷你悬浮胶囊（轻点展开、长按弹出带热驻留状态的应用切换菜单），按应用独立记忆默认折叠状态；顶栏背景、图标与状态栏自动适配网页底色（`onPageBackgroundColorChange`）。
  - **精简高频 UIMenu + 原生分组设置页**：右上角「…」改为精简高频 `UIMenu`（收起顶栏、快速缩放、桌面版/网站原貌、刷新/首页、Antigravity 扫码与粘贴 `/r/`、下载与设置），展开「设置…」进入 `.insetGrouped` 原生分组设置页，集中管理单应用实时 `pageZoom` 缩放（50%–200% 无需刷新）、桌面版、默认折叠、滚动自动折叠、iPad 左侧应用栏、内存池热驻留状态查看与一键释放后台会话，以及 5 个应用的 `minichat://open/<slug>` 快捷指令一键复制。
  - **热驻留秒切与运行标识**：顶栏左右轻扫可在热驻留应用间秒切（仅 1 个热会话时不触发冷启动并轻震提示），应用切换菜单与 App Rail 实时标注当前运行及后台热驻留状态。
  - **iPad mini 6 横屏可折叠 54pt 左侧 App Rail**：横屏宽屏（≥900pt）自动显示左侧 54pt 应用栏并完全释放顶部 46pt 横栏高度，底部收纳历史侧栏、返回/首页、刷新、高频更多菜单与一键收起按钮；竖屏或分屏窄屏自动回落为移动折叠态。
- **0.26.108** 升级为低版本 iOS 现代应用容器（`shell 2.0.0`）：在完整保留 ChatGPT / Gemini 原有体验的基础上，新增 **Antigravity**（贴近最新 Antigravity Mobile iOS 手机端交互：同 Google 账号直连云端代理与已开启 Remote Control 的电脑，首页直达控制台，菜单内提供可选扫码/粘贴 `/r/` 快捷接管对话及单层模态 OAuth/Drive Picker 子窗口）、**Google 云端硬盘**（支持文件夹上传、Docs/Sheets/Slides 在线预览与系统「文件」App 共享）与 **Google 相册**（支持保留原图/原视频上传、下载后一键保存到系统相册）；与 Gemini 共享持久化 Google 容器免重复登录，新增 iPhone/iPad 自适应顶栏与全宽显示、按应用切换桌面版/移动版、保持屏幕常亮、单站清缓存、LRU 双会话内存池与 `minichat://` 快捷启动。
- 轻点顶部应用名称可按分组切换 **ChatGPT / Gemini / Antigravity / Google 云端硬盘 / Google 相册**。ChatGPT 与 Gemini 保持原有增强聊天外壳（iPhone 左滑/点左上角打开历史，横屏阅读区最宽 599 点；iPad 宽屏 ≥900 点左右分栏）。Antigravity、Google 云端硬盘与 Google 相册使用纯净应用外壳，在 iPhone 横屏与 iPad 上均解除 599 点限制全宽显示；iPad 宽屏顶栏自动展开前进与移动/桌面版快捷按钮，左边缘右滑可返回上一页。
- **主屏独立图标快捷启动**：配合 iOS「快捷指令」打开 URL，支持 `minichat://open/chatgpt`、`minichat://open/gemini`、`minichat://open/antigravity`（可选 `?url=https%3A%2F%2Fantigravity.google.com%2Fr%2F...`）、`minichat://open/drive`、`minichat://open/photos`，无需安装多份 GeckoView 即可在主屏一键直达对应应用。
- 历史栏显示当前网站侧栏已加载的对话，最多 150 条，支持置顶与按月分组。搜索只筛选这些标题。下拉可重新读取并在同步完成后结束刷新动画。看到「正在同步网站历史」时请稍等。侧栏样式隐藏时保留布局盒模型以提高列表挂载率，仍读不到时恢复网站控件，并在能识别历史按钮时尝试展开。也可以随时点「查看网站历史」。
- 自动切到网站历史后，进入另一条对话会尝试恢复 MiniChat 界面。也可点右上角「…」→「恢复 MiniChat 界面」。如果 iPad 正在用停靠键盘输入，自动同步不会强行切换网页布局。
- 重开时，ChatGPT 先访问首页，Gemini 优先使用上次识别出的账号入口。仅保存类似 `/u/1/app` 的入口路径，不保存会话链接或密码。账号是否需要重新验证由网站决定，侧栏暂时为空并不代表已退出登录。
- 停靠键盘弹出时缩短网页可见高度，收起时恢复。iPad 浮动键盘不会推动整个页面，挡住输入框时可拖动键盘。切换平台和恢复前台时重新同步布局和方向。
- 用 TrollStore 打开 `MiniChat.tipa`。独立应用 ID 为 `io.github.minichat.focus`。无需删除官方 ChatGPT 或 Reynard。首次使用需登录网页版。
- **0.26.103 起**，先在多任务界面关闭旧版，用 TrollStore 覆盖安装。不要卸载旧版。首次默认打开 ChatGPT，原有 ChatGPT 网站数据继续沿用。
- 首次打开 Gemini 后，在官网点「登录」，或打开「账户与设置」→「登录 Gemini」。两个平台可以分别使用不同账号。应用不会代填账号、读取密码或把登录凭证同步到另一台设备。
- 最多同时保活 2 个活跃页面会话（LRU 内存池）；切换第 3 个应用或收到系统内存警告时自动回收最久未用的后台会话，并在重新切回时恢复非聊天应用的安全同源路径（不保留敏感查询参数）。下载列表在应用内共用，已完成文件同时暴露在系统「文件」→ MiniChat → Downloads。
- 从侧栏底部「账户与设置」或右上角「…」进入菜单，可切换桌面版/移动版、保持屏幕常亮、清理本站缓存（保留登录态）、重置站点权限、查看下载和更新；在 Antigravity 下登录同 Google 账号即可直连云端与电脑，也可按需在菜单里扫码或粘贴 `/r/` 链接快速接管指定会话。
- Gemini、Antigravity、Google 云端硬盘与 Google 相册共享同一个持久化 GeckoView Google 存储上下文（`gvctx67656d696e69`），覆盖安装旧版后无需重新登录；ChatGPT 保留原有默认上下文。首次加载会有初始化时间，若超过 18 秒未收到内容绘制回调，会出现重试入口。
- 在网页模型选择器中选择账户可用的模型。订阅和历史沿用同一账号与工作区。无需 API Key。本项目没有自己的对话中转或登录服务器。
- 保留上游的媒体和文件处理，实际语音、相机、下载与网站登录兼容性需实测。不能保证原生专有的屏幕共享、后台语音、推送、实时视频或将来的所有功能。
- **信任边界**：TrollStore 版沿用上游用于 JIT 等功能的高权限，包括非沙盒访问权限。只安装自己信任的版本，见 [上游说明](https://github.com/minh-ton/reynard-browser/issues/130)。静态校验不能代替安全审计。

### 更新

工作流计划每天 UTC 03:41 检查上游正式发布。检测到新的兼容版本时尝试构建，检查发布摘要、界面入口、安装包、代码页和内核后发布。GitHub 定时任务可能延迟，长期无活动的公开仓库可能被 GitHub 暂停。若上游改动导致构建失败，保留之前版本。自动构建没有真机测试。

应用冷启动时先加载聊天页，约 8 秒后再读取本仓库的 `updatefeed.json`。发现更新会提示，可选择「跳过此版本」暂不再提醒。若要跳转 TrollStore，可在 TrollStore 设置开启 URL Scheme 并确认安装。也可从发布页下载新包覆盖安装，无需开启 URL Scheme。请勿先卸载。手动检查可以在「账户与设置」中点「查看更新」。

### 构建与源码

首版使用 [Reynard 0.26.1 源码](https://github.com/minh-ton/reynard-browser/tree/53bdb2006af1b9fba208778431553545174d6581)、[完整上游发布包](https://github.com/minh-ton/reynard-browser/releases/tag/0.26.1) 及 [Firefox 162.0.2 对应源码](https://github.com/mozilla-firefox/firefox/tree/240969af5975604545e2a230c17bcb3868808f45)。后续每个发布版本的上游标签见发布说明。可从 https://github.com/minh-ton/reynard-browser 按该标签递归克隆完整源码及 Firefox 子模块，构建步骤见上游 README、patches 目录及 tools/release。版本摘要保存在每版的 updatefeed.json 内。

本项目从 [GPT-13 的固定提交](https://github.com/JKleissJL/GPT-13/tree/fcf6960626515674e28122c4d25fdd7d188a9c5f) 移植了 Swift 客户端，新增平台切换、独立登录空间与分平台导航规则。详见 [上游声明](NOTICE.md)。沿用 Reynard 的启动和 Gecko 运行环境，主窗口直接指定 MiniChatSceneDelegate，移除旧品牌分享扩展。通过独立的 GeckoSession 创建聊天页面。containers.py 在创建浏览器之前为 Gemini 的原生窗口指定持久上下文。原生导航通过 GeckoView 窗口消息与顶层页面的内容组件通信。在识别到支持的聊天页和输入框后，组件应用可撤销的样式表，按需读取网站侧栏标题及对话路径。历史面板不另存这些标题，切换平台或退出登录时立即清空列表，退到后台时隐藏列表以防多任务截图泄露。不会通过第三方 API 获取对话内容。更改的资源适用 MPL 2.0。macOS 任务重新签名并验证 GeckoView 框架。使用独立的主程序和 Helper 标识。

在 GitHub Actions 手动运行 Track Reynard releases 可从头构建。macOS 上通过 Xcode、Git、gh 执行以下步骤。脚本按上游版本下载并核验发布包，重建 Swift 模块声明，使用 Node.js 测试页面适配和隔离，执行 Swift 跳转与布局测试，使用真实 GeckoView 编译及链接客户端。

```bash
bash compile.sh
```

将 build 下的 context 目录、MiniChat.dylib、engine-tag、base-commit 和 firefox-commit 放到 Windows 项目同名目录中，使用 Python 3.14、LLVM 和已登录的 GitHub CLI 打包。

```powershell
python -m pip install --only-binary=:all: -r requirements.txt
python package.py --latest
python verify.py
```

上游版本变化时须重新编译 Swift 界面。macOS 构建任务使用 AppKit 和模拟安全区、键盘位置检查客户端共用的 Auto Layout 约束。双平台导航、存储上下文、窗口入口、引擎版本、下载摘要、签名代码页、处理器和应用标识均通过验证后才允许发布。无真机自动化测试。

### 许可

本项目基于 Minh Ton 和其他贡献者的 Reynard、JKleissJL 和其他贡献者的 GPT-13，遵循 [GNU GPL v3](LICENSE)。Firefox 部分保留 [Mozilla 及第三方许可](LICENSE.firefox)。上游源码、依赖、补丁和构建脚本可在上述链接免费获取。名称与商标归各自权利人所有。

