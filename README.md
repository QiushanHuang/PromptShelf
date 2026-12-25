<a id="english"></a>

<p align="center">
  <img src="docs/images/icon.png" width="116" alt="PromptShelf">
</p>
<h1 align="center">PromptShelf</h1>
<p align="center">
  Keep reusable prompts in your Mac’s menu bar. Preview a prompt at the notch, copy it with a keystroke, or open the full library to edit.
</p>
<p align="center">
  <a href="#english"><img src="https://img.shields.io/badge/English-Read-203633" alt="English"></a>
  <a href="#中文"><img src="https://img.shields.io/badge/简体中文-阅读-17644f" alt="简体中文"></a>
</p>
<p align="center">
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/latest"><img src="https://img.shields.io/github/v/release/QiushanHuang/PromptShelf?color=17644f" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-222a2a" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-17644f" alt="Apple Silicon">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-203633" alt="MIT license"></a>
</p>
<p align="center">
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.0/PromptShelf-0.12.0-macos-arm64.dmg"><strong>Download DMG</strong></a> ·
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.0/PromptShelf-0.12.0-macos-arm64.zip">ZIP</a> ·
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.0/SHA256SUMS.txt">Checksums</a> ·
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.0/Starter.json">12 sample prompts</a>
</p>

![PromptShelf workbench showing editable prompts, folders and per-prompt copy buttons](docs/images/browse.jpg)

## Try it in a minute

1. Open the DMG and drag **PromptShelf** to **Applications**. The v0.12.0 download is for Apple Silicon Macs running macOS 14 or later. The interface is in Simplified Chinese.
2. Launch the app. Choose **新建提示词** to write your first prompt. Or [download Starter.json](https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.0/Starter.json), choose **导入**, and keep **保留原分类与置顶** enabled.
3. Press **⇧⌘P**, type `U3`, and press **Return**. The sample has a Chinese title and an English body. Paste it into any editor with **⌘V**.

> [!IMPORTANT]
> The download is ad-hoc signed and has not been notarized by Apple. Verify the [SHA-256 checksums](https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.0/SHA256SUMS.txt) before opening it. If macOS blocks a trusted copy, follow [Apple’s instructions](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac). You can also [build from source](docs/BUILD.md).

## From a shortcut to a full editor

| At the notch | From any Mac menu bar |
|:---:|:---:|
| <img src="docs/images/notch.jpg" width="362" alt="Notch panel with topic filters and five numbered results"> | <img src="docs/images/launcher.jpg" width="502" alt="Search panel with nested folders, matches and a preview"> |
| Hover over a title to read the full text in a floating window. **⌘1–5** copies one of the first five matches. | Search titles, text, tags and categories. Use **↑ ↓** to select and **Return** to copy. |

The notch follows the camera cutout when collapsed. The menu bar and configurable shortcut also work on displays without a notch. Change the activation mode in **设置 → 灵动岛**.

**Write longer prompts.** Use **⌘1** in the workbench for split editing, Markdown preview and nested folders. Changes save automatically. An incomplete entry stays in drafts.

![Split editor with an editable title, folder, tags, formatting and preview controls](docs/images/editor.jpg)

**Scan several prompts.** Switch to **⌘2** to edit cards in place. Put a variable like `{{audience}}` in a prompt, then use the braces button to fill it for a single copy. The template stays intact.

**Organize in batches.** Filter, select multiple saved prompts, then choose their destination. Undo the last batch move during the same session. Save related links, tools, skills and notes in **资料库**.

[Batch organization](docs/images/organize.jpg) · [Preferences](docs/images/settings.jpg) · [Release notes](CHANGELOG.md)

## Keyboard shortcuts

| Where | Keys | Action |
|---|---|---|
| Anywhere | ⇧⌘P | Open the quick panel. Change this in **设置 → 全局快捷键**. |
| Quick panel or notch | ↵ / ⇧↵ | Copy / copy and paste into the previous application |
| Notch | ⌘1–5 | Copy the corresponding result |
| Workbench | ⌘1 / ⌘2 | Split editor / continuous browsing |
| Workbench | ⌘F / ⌘K | Filter the current list / search across the library |
| Workbench | ⌘N / ⌘↵ | New prompt / copy the selected body |

## Local data and permissions

- The library starts empty. Screenshots use sample data. No account or model API key is needed. PromptShelf stores and copies text locally.
- Ordinary copying works without Accessibility access. Optional automatic paste uses macOS Accessibility permission. Opening a saved web link uses your browser.
- The public build uses `~/Library/Application Support/PromptShelf/promptly.sqlite`. Use **设置 → 完整备份与恢复** for a complete backup. The JSON export contains saved prompts and folders. Drafts and reference records require the full backup.
- [Build and test](docs/BUILD.md) · [Licenses and attribution](docs/ACKNOWLEDGMENTS.md) · [Report an issue](https://github.com/QiushanHuang/PromptShelf/issues)

---

<a id="中文"></a>

## PromptShelf · 提示词管理工具

在菜单栏或 MacBook 刘海里快速找提示词，悬停看全文，按回车复制。需要整理或长时间写作时，打开独立工作台。

**[下载 Mac 安装包](https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.0/PromptShelf-0.12.0-macos-arm64.dmg)** · [ZIP](https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.0/PromptShelf-0.12.0-macos-arm64.zip) · [校验值](https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.0/SHA256SUMS.txt) · [12 条示例提示词](https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.0/Starter.json) · [English](#english)

适用于 Apple 芯片 Mac，要求 macOS 14 或更高版本，界面为简体中文。安装包使用临时签名，未经 Apple 公证。请先核对 SHA-256 校验值。若系统拦截，请参阅 [Apple 的说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)，也可[从源码构建](docs/BUILD.md)。

### 第一次使用

1. 将 **PromptShelf.app** 拖进「应用程序」并打开。第一次启动时会显示工作台。
2. 选「新建提示词」，或下载上方示例库，点「导入」并勾选「保留原分类与置顶」。
3. 按 **⇧⌘P**，输入 `U3` 找到「改写提示词，只返回新版」。按回车复制，回到需要输入的地方按 **⌘V** 粘贴。

<p align="center"><img src="docs/images/notch.jpg" width="440" alt="刘海面板中的常用指令、项目工作流、置顶和最近使用"></p>

### 快速取用

- **刘海**　收起时贴合物理刘海。鼠标停在标题上会浮出正文，长文可以滚动。按 **⌘1–5** 直接复制前五条中的对应条目。
- **菜单栏和快捷键**　没有刘海也能用。按 **↑ ↓** 选择，**回车** 复制，**⇧回车** 可自动粘贴。只有自动粘贴需要辅助功能权限。
- **分类**　示例库演示「常用指令」与「项目工作流」两个快捷入口。保留这两个顶层名称即可沿用对应筛选，其他分类都能从「全库」进入。

### 写作和整理

| 想做什么 | 在工作台里操作 |
|---|---|
| 翻看并修改短提示词 | **⌘2** 连续浏览，直接编辑标题和正文 |
| 写长提示词 | **⌘1** 分栏编辑，支持 Markdown 预览、专注模式和自动保存 |
| 找一段熟悉的内容 | **⌘F** 筛选当前列表，**⌘K** 查找提示词、分类、资料和操作 |
| 重复使用一个模板 | 写入 `{{目标读者}}` 等变量，用花括号按钮填写后复制 |
| 整理整批提示词 | 点工具栏的「批量归类」，勾选条目，选择目标分类。当前会话可撤销上一次移动 |
| 保存技能与网页 | 在「资料库」记录工具、技能、链接和操作步骤 |

![多选后按目标分类整理提示词](docs/images/organize.jpg)

公开版从空库开始，截图使用示例数据。数据保存在本机，不需要账号或模型密钥。JSON 导出用于迁移已保存的提示词和分类。草稿及资料请通过「设置 → 完整备份与恢复」一同备份。

[设置界面](docs/images/settings.jpg) · [开发与验证](docs/BUILD.md) · [版本记录](CHANGELOG.md) · [许可与致谢](docs/ACKNOWLEDGMENTS.md) · [反馈问题](https://github.com/QiushanHuang/PromptShelf/issues)

基于 [Promptly](https://github.com/nabobery/Promptly) 开发，遵循 [MIT 许可](LICENSE)。Built on Promptly, with upstream credits retained.
