<img src="Assets/MiniChat.png" width="96" alt="MiniChat 白底图标，六瓣交织图形采用 Gemini 风格的四色渐变">

# MiniChat

适用于 TrollStore 的非官方 ChatGPT 和 Gemini 网页客户端。通过 [Reynard](https://github.com/minh-ton/reynard-browser) 和 Gecko 直接连接 [ChatGPT](https://chatgpt.com/) 和 [Gemini](https://gemini.google.com/app)。本项目与 OpenAI、Google、Mozilla 和 Reynard 作者没有隶属关系。图标中的标志用于说明支持的平台，相关商标归各自权利人所有。

[下载 MiniChat.tipa](https://github.com/20200665204/MiniChat/releases/latest/download/MiniChat.tipa) · [下载 MiniChat.ipa](https://github.com/20200665204/MiniChat/releases/latest/download/MiniChat.ipa) · [版本和 SHA-256](https://github.com/20200665204/MiniChat/releases/latest) · [构建状态](https://github.com/20200665204/MiniChat/actions)

### 安装与使用

- 面向 iPhone 13 mini（iOS 15.6.1）和 iPad mini 6（iPadOS 16.6）。这是实验构建，尚未完成这两款设备的真机验证。
- **0.26.104 起**，两个下载包内容相同，用 TrollStore 任选一个覆盖安装。iPad 使用平板标识和窗口可用宽度，横屏为侧栏留出空间，竖屏可在网页内收起侧栏。侧栏是否默认展开由网站和账户设置决定。iPhone 横竖屏都使用手机标识，页面在安全区域内居中，最宽 599 点。保留默认缩放与网站自身的响应式布局。
- 停靠键盘弹出时缩短网页可见高度，收起时恢复。iPad 浮动键盘不会推动整个页面，挡住输入框时可拖动键盘。切换平台和恢复前台时重新同步布局和方向。
- 用 TrollStore 打开 `MiniChat.tipa`。独立应用 ID 为 `io.github.minichat.focus`。无需删除官方 ChatGPT 或 Reynard。首次使用需登录网页版。
- **0.26.103 起**，先在多任务界面关闭旧版，用 TrollStore 覆盖安装。不要卸载旧版。首次默认打开 ChatGPT，原有 ChatGPT 网站数据继续沿用。
- 点底部的 ChatGPT / Gemini 切换。首次打开 Gemini 后，在官网点「登录」，或点右下角齿轮 → 登录 Gemini。两个平台可以分别使用不同账号。应用不会代填账号、读取密码或把登录凭证同步到另一台设备。
- 两个页面按需创建。只要系统没有回收页面，来回切换不会重新加载。应用重新启动时打开上次平台的首页，网站可能要求重新验证。切换不会自动复制对话，两个站点的记录由各自账号管理。下载列表在应用内共用。
- iPhone 的刷新与下载放在齿轮菜单里，iPad 还提供底部快捷按钮。菜单会显示当前域名。登录页如遇异常，可点齿轮返回当前平台首页。Google 登录可能要求额外验证或限制浏览器，实际兼容性取决于服务方。
- Gemini 使用单独持久的 GeckoView 存储上下文。ChatGPT 保留此前的默认上下文。首次加载会有初始化时间，若超过 18 秒未收到内容绘制回调，会出现重试入口。
- 在网页模型选择器中选择账户可用的模型。订阅和历史沿用同一账号与工作区。无需 API Key。本项目没有自己的对话中转或登录服务器。
- 保留上游的媒体和文件处理，实际语音、相机、下载与网站登录兼容性需实测。不能保证原生专有的屏幕共享、后台语音、推送、实时视频或将来的所有功能。
- **信任边界**：TrollStore 版沿用上游用于 JIT 等功能的高权限，包括非沙盒访问权限。只安装自己信任的版本，见 [上游说明](https://github.com/minh-ton/reynard-browser/issues/130)。静态校验不能代替安全审计。

### 更新

工作流计划每天 UTC 03:41 检查上游正式发布。检测到新的兼容版本时尝试构建，检查发布摘要、界面入口、安装包、代码页和内核后发布。GitHub 定时任务可能延迟，长期无活动的公开仓库可能被 GitHub 暂停。若上游改动导致构建失败，保留之前版本。自动构建没有真机测试。

应用冷启动时由专用界面读取本仓库的 `updatefeed.json`。发现更新会提示。若要跳转 TrollStore，可在 TrollStore 设置开启 URL Scheme 并确认安装。也可从发布页下载新包覆盖安装，无需开启 URL Scheme。请勿先卸载。手动检查可以点击底部齿轮 → 查看更新。

### 构建与源码

首版使用 [Reynard 0.26.1 源码](https://github.com/minh-ton/reynard-browser/tree/53bdb2006af1b9fba208778431553545174d6581)、[完整上游发布包](https://github.com/minh-ton/reynard-browser/releases/tag/0.26.1) 及 [Firefox 162.0.2 对应源码](https://github.com/mozilla-firefox/firefox/tree/240969af5975604545e2a230c17bcb3868808f45)。后续每个发布版本的上游标签见发布说明。可从 https://github.com/minh-ton/reynard-browser 按该标签递归克隆完整源码及 Firefox 子模块，构建步骤见上游 README、patches 目录及 tools/release。版本摘要保存在每版的 updatefeed.json 内。

本项目从 [GPT-13 的固定提交](https://github.com/JKleissJL/GPT-13/tree/fcf6960626515674e28122c4d25fdd7d188a9c5f) 移植了 Swift 客户端，新增平台切换、独立登录空间与分平台导航规则。详见 [上游声明](NOTICE.md)。沿用 Reynard 的启动和 Gecko 运行环境，主窗口直接指定 MiniChatSceneDelegate，移除旧品牌分享扩展。通过独立的 GeckoSession 创建聊天页面。containers.py 在创建浏览器之前为 Gemini 的原生窗口指定持久上下文，修改的是 GeckoView 初始化资源，不向两个网站插入脚本。更改的资源适用 MPL 2.0。macOS 任务重新签名并验证 GeckoView 框架。使用独立的主程序和 Helper 标识。

在 GitHub Actions 手动运行 Track Reynard releases 可从头构建。macOS 上通过 Xcode、Git、gh 执行以下步骤。脚本按上游版本下载并核验发布包，重建 Swift 模块声明，执行跳转测试，使用真实 GeckoView 编译及链接客户端。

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

