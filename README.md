# MiniChat

适用于 TrollStore 的非官方 ChatGPT 网页客户端。使用 [Reynard](https://github.com/minh-ton/reynard-browser) 和 Gecko，直接连接 [chatgpt.com](https://chatgpt.com)。本项目与 OpenAI、Mozilla 和 Reynard 作者没有隶属关系。

[下载 MiniChat.tipa](https://github.com/20200665204/MiniChat/releases/latest/download/MiniChat.tipa) · [版本和 SHA-256](https://github.com/20200665204/MiniChat/releases/latest) · [构建状态](https://github.com/20200665204/MiniChat/actions)

### 安装与使用

- 面向 iPhone 13 mini（iOS 15.6.1）和 iPad mini 6（iPadOS 16.6）。这是实验构建，尚未完成这两款设备的真机验证。
- 用 TrollStore 打开 `MiniChat.tipa`。独立应用 ID 为 `io.github.minichat.focus`。无需删除官方 ChatGPT 或 Reynard。首次使用需登录网页版。
- **0.26.102 起，直接创建独立的 GPT-13 单站点窗口**。第一次打开进入 https://chatgpt.com/auth/login ，到过聊天主页或会话后，后续冷启动请求 ChatGPT 首页。登录状态由网页管理。下方工具条依次是返回、刷新、ChatGPT 首页、下载、设置。设置里可以再次打开登录页或检查版本。没有浏览器地址栏、搜索框或标签页。
- 从旧版更新时，先在多任务界面关闭旧版，再使用 TrollStore 覆盖安装。新版设置页会显示版本号和当前站点。首次进入时可能要等待 Gecko 初始化，18 秒内没有收到内容绘制回调则出现重试入口。登录服务、网络或网站兼容性仍可能导致加载失败。
- 在网页模型选择器中选择账户可用的模型。订阅和历史沿用同一账号与工作区。无需 API Key。本项目没有自己的对话中转或登录服务器。
- 保留上游的媒体和文件处理，实际语音、相机、下载与网站登录兼容性需实测。不能保证原生专有的屏幕共享、后台语音、推送、实时视频或将来的所有功能。
- **信任边界**：TrollStore 版沿用上游用于 JIT 等功能的高权限，包括非沙盒访问权限。只安装自己信任的版本，见 [上游说明](https://github.com/minh-ton/reynard-browser/issues/130)。静态校验不能代替安全审计。

### 更新

工作流计划每天 UTC 03:41 检查上游正式发布。检测到新的兼容版本时尝试构建，检查发布摘要、界面入口、安装包、代码页和内核后发布。GitHub 定时任务可能延迟，长期无活动的公开仓库可能被 GitHub 暂停。若上游改动导致构建失败，保留之前版本。自动构建没有真机测试。

应用冷启动时由专用界面读取本仓库的 `updatefeed.json`。发现更新会提示。若要跳转 TrollStore，可在 TrollStore 设置开启 URL Scheme 并确认安装。也可从发布页下载新包覆盖安装，无需开启 URL Scheme。请勿先卸载。手动检查可以点击底部齿轮 → 查看更新。

### 构建与源码

首版使用 [Reynard 0.26.1 源码](https://github.com/minh-ton/reynard-browser/tree/53bdb2006af1b9fba208778431553545174d6581)、[完整上游发布包](https://github.com/minh-ton/reynard-browser/releases/tag/0.26.1) 及 [Firefox 162.0.2 对应源码](https://github.com/mozilla-firefox/firefox/tree/240969af5975604545e2a230c17bcb3868808f45)。后续每个发布版本的上游标签见发布说明。可从 https://github.com/minh-ton/reynard-browser 按该标签递归克隆完整源码及 Firefox 子模块，构建步骤见上游 README、patches 目录及 tools/release。版本摘要保存在每版的 updatefeed.json 内。

本项目从 [GPT-13 的固定提交](https://github.com/JKleissJL/GPT-13/tree/fcf6960626515674e28122c4d25fdd7d188a9c5f) 移植了 Swift 单站点客户端，并适配了新的 GeckoView 接口、下载流、iPad 分享、首次登录、页面恢复和更新检查。详见 [上游声明](NOTICE.md)。沿用 Reynard 的启动和 Gecko 运行环境，主窗口直接指定 MiniChatSceneDelegate，移除旧品牌分享扩展。没有通过首页设置或新标签指令打开聊天。使用独立的主程序和 Helper 标识。

在 GitHub Actions 手动运行 Track Reynard releases 可从头构建。macOS 上通过 Xcode、Git、gh 执行以下步骤。脚本按上游版本下载并核验发布包，重建 Swift 模块声明，执行跳转测试，使用真实 GeckoView 编译及链接客户端。

```bash
bash compile.sh
```

将 build 下的 MiniChat.dylib、engine-tag、base-commit 和 firefox-commit 放到 Windows 项目同名目录中，使用 Python 3.14、LLVM 和已登录的 GitHub CLI 打包。

```powershell
python -m pip install --only-binary=:all: -r requirements.txt
python package.py --latest
python verify.py
```

上游版本变化时须重新编译 Swift 界面。窗口入口、引擎版本、下载摘要、签名代码页、处理器和应用标识均通过验证后才允许发布。无真机自动化测试。

### 许可

本项目基于 Minh Ton 和其他贡献者的 Reynard、JKleissJL 和其他贡献者的 GPT-13，遵循 [GNU GPL v3](LICENSE)。Firefox 部分保留 [Mozilla 及第三方许可](LICENSE.firefox)。上游源码、依赖、补丁和构建脚本可在上述链接免费获取。名称与商标归各自权利人所有。

