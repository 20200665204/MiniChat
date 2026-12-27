<img src="Assets/MiniChat.png" width="96" alt="MiniChat 白底图标，六瓣交织图形采用 Gemini 风格的四色渐变">

# MiniChat

适用于 TrollStore 的非官方 ChatGPT 和 Gemini 网页客户端。通过 [Reynard](https://github.com/minh-ton/reynard-browser) 和 Gecko 直接连接 [ChatGPT](https://chatgpt.com/) 和 [Gemini](https://gemini.google.com/app)。本项目与 OpenAI、Google、Mozilla 和 Reynard 作者没有隶属关系。图标中的标志用于说明支持的平台，相关商标归各自权利人所有。

[下载 MiniChat.tipa](https://github.com/20200665204/MiniChat/releases/latest/download/MiniChat.tipa) · [版本和 SHA-256](https://github.com/20200665204/MiniChat/releases/latest) · [构建状态](https://github.com/20200665204/MiniChat/actions)

### 安装与使用

- 面向 iPhone 13 mini（iOS 15.6.1）和 iPad mini 6（iPadOS 16.6）。这是实验构建，尚未完成这两款设备的真机验证。
- **0.26.107** 沿用原生顶部栏与双平台隔离架构，重点修复网页弹窗取消/关闭挂起、下载取消后后台读取未停止及中文附件名解析问题；新增内存紧张时优先回收隐藏平台会话、照片多选上传与「重置站点权限」入口，并补全 Google 各区域登录页的 UA 兼容策略。
- 轻点当前平台名称切换 ChatGPT / Gemini。iPhone 点左上角或从左边缘向右滑打开历史，在右上角新建对话。横屏仍用手机标识，网页在安全区域内居中，最宽 599 点。
- iPad 使用平板标识。可用宽度达到 900 点时默认左右分栏，侧栏顶部可收起或新建对话。竖屏和窄窗口用抽屉，内容宽度随窗口变化。
- 历史栏显示当前网站侧栏已加载的对话，最多 150 条，支持置顶与按月分组。搜索只筛选这些标题。下拉可重新读取并在同步完成后结束刷新动画。看到「正在同步网站历史」时请稍等。侧栏样式隐藏时保留布局盒模型以提高列表挂载率，仍读不到时恢复网站控件，并在能识别历史按钮时尝试展开。也可以随时点「查看网站历史」。
- 自动切到网站历史后，进入另一条对话会尝试恢复 MiniChat 界面。也可点右上角「…」→「恢复 MiniChat 界面」。如果 iPad 正在用停靠键盘输入，自动同步不会强行切换网页布局。
- 重开时，ChatGPT 先访问首页，Gemini 优先使用上次识别出的账号入口。仅保存类似 `/u/1/app` 的入口路径，不保存会话链接或密码。账号是否需要重新验证由网站决定，侧栏暂时为空并不代表已退出登录。
- 停靠键盘弹出时缩短网页可见高度，收起时恢复。iPad 浮动键盘不会推动整个页面，挡住输入框时可拖动键盘。切换平台和恢复前台时重新同步布局和方向。
- 用 TrollStore 打开 `MiniChat.tipa`。独立应用 ID 为 `io.github.minichat.focus`。无需删除官方 ChatGPT 或 Reynard。首次使用需登录网页版。
- **0.26.103 起**，先在多任务界面关闭旧版，用 TrollStore 覆盖安装。不要卸载旧版。首次默认打开 ChatGPT，原有 ChatGPT 网站数据继续沿用。
- 首次打开 Gemini 后，在官网点「登录」，或打开「账户与设置」→「登录 Gemini」。两个平台可以分别使用不同账号。应用不会代填账号、读取密码或把登录凭证同步到另一台设备。
- 两个页面按需创建。只要系统没有发出内存警告回收隐藏页面，来回切换不会重新加载；收到系统内存警告时会优先释放当前未显示的后台平台会话以降低闪退风险。应用重新启动时打开上次平台的首页，网站可能要求重新验证。切换不会自动复制对话，两个站点的记录由各自账号管理。下载列表在应用内共用。
- 从侧栏底部「账户与设置」或右上角「…」进入菜单，能看到当前域名、登录、刷新、重置站点权限、下载和更新入口。点「网站原貌与模型选择」可恢复官网控件，再点「…」→「恢复 MiniChat 界面」切回。Google 登录可能要求额外验证或限制浏览器。
- Gemini 使用单独持久的 GeckoView 存储上下文。ChatGPT 保留此前的默认上下文。首次加载会有初始化时间，若超过 18 秒未收到内容绘制回调，会出现重试入口。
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

