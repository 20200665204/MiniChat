# MiniChat

适用于 TrollStore 的非官方 ChatGPT 网页客户端。使用 [Reynard](https://github.com/minh-ton/reynard-browser) 和 Gecko，直接连接 [chatgpt.com](https://chatgpt.com)。本项目与 OpenAI、Mozilla 和 Reynard 作者没有隶属关系。

[下载 MiniChat.tipa](https://github.com/20200665204/MiniChat/releases/latest/download/MiniChat.tipa) · [版本和 SHA-256](https://github.com/20200665204/MiniChat/releases/latest) · [构建状态](https://github.com/20200665204/MiniChat/actions)

### 安装与使用

- 面向 iPhone 13 mini（iOS 15.6.1）和 iPad mini 6（iPadOS 16.6）。这是实验构建，尚未完成这两款设备的真机验证。
- 用 TrollStore 打开 `MiniChat.tipa`。独立应用 ID 为 `io.github.minichat.focus`。无需删除官方 ChatGPT 或 Reynard。首次使用需登录网页版。
- 在 ChatGPT 网站内隐藏工具栏，跳到登录服务或外站时保留浏览器工具，登录时请核对网址。**两指同时双击**调出首页、后退、刷新、下载、版本和工具栏。遇到页面遮挡可选择「显示浏览器工具」，再从同一菜单恢复。
- 在网页模型选择器中选择账户可用的模型。订阅和历史沿用同一账号与工作区。无需 API Key。本项目没有自己的对话中转或登录服务器。
- 保留上游的媒体和文件处理，实际语音、相机、下载与网站登录兼容性需实测。不能保证原生专有的屏幕共享、后台语音、推送、实时视频或将来的所有功能。
- **信任边界**：TrollStore 版沿用上游用于 JIT 等功能的高权限，包括非沙盒访问权限。只安装自己信任的版本，见 [上游说明](https://github.com/minh-ton/reynard-browser/issues/130)。静态校验不能代替安全审计。

### 更新

工作流计划每天 UTC 03:41 检查上游正式发布。检测到新的兼容版本时尝试构建，检查发布摘要、界面入口、安装包、代码页和内核后发布。GitHub 定时任务可能延迟，长期无活动的公开仓库可能被 GitHub 暂停。若上游改动导致构建失败，保留之前版本。自动构建没有真机测试。

应用冷启动时使用 Reynard 更新器读取本仓库的 `updatefeed.json`。发现更新会提示。若要跳转 TrollStore，可在 TrollStore 设置开启 URL Scheme 并确认安装。也可从发布页下载新包覆盖安装，无需开启 URL Scheme。请勿先卸载。手动检查可用两指双击菜单。

### 构建与源码

首版使用 [Reynard 0.26.1 源码](https://github.com/minh-ton/reynard-browser/tree/53bdb2006af1b9fba208778431553545174d6581)、[完整上游发布包](https://github.com/minh-ton/reynard-browser/releases/tag/0.26.1) 及 [Firefox 162.0.2 对应源码](https://github.com/mozilla-firefox/firefox/tree/240969af5975604545e2a230c17bcb3868808f45)。后续每个发布版本的上游标签见发布说明。可从 https://github.com/minh-ton/reynard-browser 按该标签递归克隆完整源码及 Firefox 子模块，构建步骤见上游 README、patches 目录及 tools/release。版本摘要保存在每版的 updatefeed.json 内。

本仓库包含全部定制代码。通过 Windows LLVM 交叉编译 UIKit 模块，复用原版 TrollStore 构建产物，链接界面模块，改用独立的主程序和 Helper 标识、图标、更新源和版本号，移除使用原版 URL Scheme 的分享扩展。保留原有 JIT 组件与 Gecko 引擎。未修改 ChatGPT 网页脚本。界面依赖 Reynard 控件结构，升级后可能需要适配。

Windows x64 需要 Python 3.14、带 clang / ld64.lld / llvm-nm 的 LLVM 和可读取公开发布的 GitHub CLI。可用 LLVM_PATH 指向 LLVM 的 bin 目录。以下操作构建最新版并验证。

```powershell
python -m pip install --only-binary=:all: -r requirements.txt
python package.py --latest
python verify.py
```

离线复建首版时，可将原始 Reynard-TrollStore.tipa 和 [ldid_w64_x86_64.exe](https://github.com/ProcursusTeam/ldid/releases/tag/v2.1.5-procursus8) 放在项目根目录，省略 --latest。脚本校验两个输入文件摘要。切勿把第三方凭据放入仓库。自己的分支应改为自己的更新地址和独立应用标识，并确认 URL 长度检查通过。

### 许可

本项目基于 Minh Ton 和其他贡献者的 Reynard，遵循 [GNU GPL v3](LICENSE)。Firefox 部分保留 [Mozilla 及第三方许可](LICENSE.firefox)。上游源码、依赖、补丁和构建脚本可在上述链接免费获取。名称与商标归各自权利人所有。

