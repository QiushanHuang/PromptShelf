<a id="english"></a>
<p align="center"><img src="docs/images/icon.png" width="72" alt=""></p>
<h1 align="center">PromptShelf</h1>

<p align="center"><strong>Find and copy a saved prompt without leaving the app you’re writing in.</strong></p>

<p align="center">
  <a href="#english"><img src="docs/badges/english.svg" alt="English" height="30"></a>
  <a href="#中文"><img src="docs/badges/zh-hans.svg" alt="简体中文" height="30"></a>
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/tag/v0.13.0"><img src="docs/badges/version.svg" alt="v0.13.0" height="30"></a>
  <a href="#get-started"><img src="docs/badges/mac.svg" alt="macOS 14+ · Apple Silicon" height="30"></a>
  <a href="LICENSE"><img src="docs/badges/license.svg" alt="MIT" height="30"></a>
</p>

<p align="center">
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.13.0/PromptShelf-0.13.0-macos-arm64.dmg"><img src="docs/badges/download-en.svg" alt="Download DMG" height="30"></a>
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.13.0/PromptShelf-0.13.0-macos-arm64.zip"><img src="docs/badges/zip.svg" alt="ZIP" height="30"></a>
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.13.0/SHA256SUMS.txt"><img src="docs/badges/sha256.svg" alt="SHA-256" height="30"></a>
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.13.0/Starter.en.json"><img src="docs/badges/starter-en.svg" alt="English Samples" height="30"></a>
  <a href="docs/releases/v0.13.0.md"><img src="docs/badges/notes-en.svg" alt="Release Notes" height="30"></a>
</p>

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/notch-tour-en.png">
  <img src="docs/images/notch-tour-en.gif" width="100%" alt="Illustrated tour of notch previews, quick copying, inline editing and motion controls">
</picture>

## Get started

PromptShelf runs locally on Apple Silicon Macs with macOS 14 or later. No account or model key is required.

**Choose your language.** Open **Workbench → Settings → Language** or **Settings → General → Language**. Choose English, Simplified Chinese or System Default. The interface updates immediately. Your prompts, tags, folder names and references keep their original text.

1. Check the download against the **SHA-256** file above. Open the DMG, drag **PromptShelf** into **Applications** and launch it. The app is ad-hoc signed and hasn’t been notarized by Apple. [Apple’s guide to opening apps](https://support.apple.com/en-us/102445)
2. Choose **New Prompt**, or click **Import** and select `Starter.en.json` from **English Samples**. Leave **Keep original folders and pins** checked to try the notch filters.
3. Press **⇧⌘P**, type `U3`, and press **Return**. Paste with **⌘V**. You’ll see the saved template, including `{{Prompt}}`.

To use that template once, open **Workbench**, select **Rewrite a prompt**, click **Fill Variables**, enter the original text and choose **Copy Filled Prompt**. The template stays intact.

**Upgrading?** Let edits finish saving, quit PromptShelf and replace the app in Applications. The existing library opens automatically. No need to import samples or restore a backup.

## Find, edit and organize

| Task | In PromptShelf |
| --- | --- |
| Read a prompt while typing | Hover at the lower edge of the notch. Scroll the list and pause on a title to preview it. Click inside to keep the shelf open. |
| Copy on any display | Use the menu bar or **⇧⌘P**. Press **↑ ↓** to select and **Return** to copy. Customize the shortcut in **Settings → Quick Access**. |
| Edit several prompts | Press **⌘2** in the workbench for **Browse**. Edit cards in place. Changes save automatically. |
| Write a longer template | Press **⌘1** for **Split**. Use Markdown preview, focus mode and reusable variables. Unfinished entries stay in **Drafts**. |
| Organize a collection | Use **Move Prompts** to move a batch. Undo the last move in the current session. Keep skills, links, tools and notes in **References**. |

![Browse view with the 12 English examples and nested folders](docs/images/browse-en.jpg)

<details>
<summary>Notch, language settings and split editor</summary>

| Notch | Settings → General |
| :---: | :---: |
| <img src="docs/images/notch-en.png" width="440" alt="Notch panel with Common and Workflows filters"> | <img src="docs/images/language-en.png" width="500" alt="Language picker in native settings"> |

The sample folders **Common Commands** and **Project Workflows** provide the two notch shortcuts. **All** includes every folder. In **Notch Motion**, compare four presets, adjust the timing and bounce, or turn animation off.

![Split editor with tags, a folder picker and Markdown tools](docs/images/editor-en.jpg)
</details>

<details>
<summary>Keyboard shortcuts, permissions and backup</summary>

| Where | Keys | Action |
| --- | --- | --- |
| Quick panel or focused notch | **⇧Return** / **Esc** | Paste into the previous app / dismiss |
| Focused notch | **⌘1–5** | Copy a numbered result |
| Workbench | **⌘F** / **⌘K** | Filter this list / search prompts, folders, references and commands |
| Workbench | **⌘N** / **⌘Return** | Create a prompt / copy the selected prompt |

Only automatic paste needs Accessibility permission. Ordinary copy works without it.

The library lives at `~/Library/Application Support/PromptShelf/promptly.sqlite`. JSON exports include saved prompts and folders. Use **Settings → Full Backup & Restore** to include drafts and references. Restoring replaces the current library.
</details>

Based on [Promptly](https://github.com/nabobery/Promptly) by Avinash Changrani. Distributed under the MIT license.

<p align="center">
  <a href="docs/images/notch-tour-en.png"><img src="docs/badges/static-en.svg" alt="Still image" height="30"></a>
  <a href="docs/BUILD.md"><img src="docs/badges/build-en.svg" alt="Build from source" height="30"></a>
  <a href="CHANGELOG.md"><img src="docs/badges/changes-en.svg" alt="Changelog" height="30"></a>
  <a href="https://github.com/QiushanHuang/PromptShelf/issues"><img src="docs/badges/feedback-en.svg" alt="Report an issue" height="30"></a>
  <a href="docs/ACKNOWLEDGMENTS.md"><img src="docs/badges/credits-en.svg" alt="Credits" height="30"></a>
  <a href="#中文"><img src="docs/badges/zh-hans.svg" alt="简体中文" height="30"></a>
</p>

---

<a id="中文"></a>
<h2 align="center">PromptShelf · 提示词管理</h2>

<p align="center"><strong>在 Mac 刘海或菜单栏取用提示词，打开工作台集中编辑和整理。</strong></p>

<p align="center">
  <a href="#english"><img src="docs/badges/english.svg" alt="English" height="30"></a>
  <a href="#中文"><img src="docs/badges/zh-hans.svg" alt="简体中文" height="30"></a>
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/tag/v0.13.0"><img src="docs/badges/version.svg" alt="v0.13.0" height="30"></a>
  <a href="#开始使用"><img src="docs/badges/mac.svg" alt="macOS 14+ · Apple Silicon" height="30"></a>
  <a href="LICENSE"><img src="docs/badges/license.svg" alt="MIT" height="30"></a>
</p>

<p align="center">
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.13.0/PromptShelf-0.13.0-macos-arm64.dmg"><img src="docs/badges/download-zh.svg" alt="下载 DMG" height="30"></a>
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.13.0/PromptShelf-0.13.0-macos-arm64.zip"><img src="docs/badges/zip.svg" alt="ZIP" height="30"></a>
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.13.0/SHA256SUMS.txt"><img src="docs/badges/sha256.svg" alt="SHA-256" height="30"></a>
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.13.0/Starter.json"><img src="docs/badges/starter-zh.svg" alt="中文示例库" height="30"></a>
  <a href="docs/releases/v0.13.0.md#中文"><img src="docs/badges/notes-zh.svg" alt="更新说明" height="30"></a>
</p>

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/notch-tour.png">
  <img src="docs/images/notch-tour.gif" width="100%" alt="功能演示，依次展示刘海预览、搜索复制、原地编辑和调整动效">
</picture>

## 开始使用

PromptShelf 适用于搭载 Apple 芯片、运行 macOS 14 或更高版本的 Mac。提示词保存在本机，无需账号或模型密钥。

**切换语言**　打开「工作台 → 设置 → 界面语言」，或在原生「设置 → 通用 → 界面语言」里选择简体中文、英语或跟随系统。切换后立即生效。提示词、标签、分类名称和资料原文保持不变。

1. 用上方的 **SHA-256** 文件核对下载。打开 DMG，把 **PromptShelf** 拖入「应用程序」并启动。安装包采用临时签名，未经 Apple 公证。[查看 Apple 的安全说明](https://support.apple.com/zh-cn/102445)
2. 点「新建提示词」开始写作，或下载上方的「中文示例库」，点「导入」选择 `Starter.json`。勾选「保留原分类与置顶」，可体验刘海的快捷分类。
3. 导入示例后，按 **⇧⌘P**，输入 `U3`，回车复制。用 **⌘V** 粘贴，可以看到带有 `{{Prompt}}` 占位符的英文模板。

只想替换这一次的内容，可以在工作台选中「改写提示词，只返回新版」，点「填写变量」，输入原文后点「复制填好的正文」。原模板会保留。

**从旧版升级**　等编辑内容保存完毕，退出 PromptShelf，用新版替换「应用程序」中的旧版。原资料库会自动打开，无需重新导入示例或恢复备份。

## 查找、编辑与整理

| 想做的事 | 操作 |
| --- | --- |
| 边写边看提示词 | 悬停在刘海下沿，滚动列表，停在标题上看正文。点面板内部可保持展开。 |
| 在任意显示器复制 | 点击菜单栏图标或按 **⇧⌘P**。用 **↑ ↓** 选择，回车复制。全局快捷键可在「设置 → 快速调用」修改。 |
| 连续修改短提示词 | 工作台按 **⌘2** 进入「浏览」，直接修改每张卡片的标题和正文，自动保存。 |
| 写长文和模板 | 按 **⌘1** 进入「分栏」，支持 Markdown 预览、专注编辑和可复用变量。未写完的内容留在草稿里。 |
| 批量整理 | 点「批量归类」移动多条提示词，当前会话可撤销上一次移动。技能、网页、工具和笔记放进「资料库」。 |

![中文示例库的 12 条提示词、嵌套分类和连续浏览界面](docs/images/browse-zh.jpg)

<details>
<summary>查看刘海、语言设置和分栏编辑界面</summary>

| 灵动岛 | 设置 → 通用 |
| :---: | :---: |
| <img src="docs/images/notch-zh.png" width="440" alt="刘海里的常用指令、项目工作流和编号快捷键"> | <img src="docs/images/language-zh.png" width="500" alt="原生通用设置顶部的界面语言选择器"> |

示例库中的「常用指令」和「项目工作流」是刘海的两个快捷分类。「全库」可查找其他分类。在「灵动岛动画」里能预览四种动效，调整展开、收起、回弹和悬停等待时间，也可关闭动画。

![分栏编辑器的标签、分类选择和 Markdown 工具](docs/images/editor-zh.jpg)
</details>

<details>
<summary>快捷键、权限与备份</summary>

| 位置 | 按键 | 操作 |
| --- | --- | --- |
| 快捷面板或已聚焦的刘海 | **⇧回车** / **Esc** | 自动粘贴到原应用 / 收起 |
| 已聚焦的刘海 | **⌘1–5** | 复制对应编号的提示词 |
| 工作台 | **⌘F** / **⌘K** | 筛选当前列表 / 查找提示词、分类、资料和操作 |
| 工作台 | **⌘N** / **⌘回车** | 新建提示词 / 复制选中提示词的正文 |

普通复制无需授权，只有自动粘贴需要「辅助功能」权限。

资料库位于 `~/Library/Application Support/PromptShelf/promptly.sqlite`。JSON 导出包含已保存的提示词和分类。要同时保留草稿和资料库记录，请用「设置 → 完整备份与恢复」。恢复会替换当前资料库。
</details>

基于 Avinash Changrani 的 [Promptly](https://github.com/nabobery/Promptly) 开发，沿用 MIT 许可。

<p align="center">
  <a href="docs/images/notch-tour.png"><img src="docs/badges/static-zh.svg" alt="静态图" height="30"></a>
  <a href="docs/BUILD.md#本地构建"><img src="docs/badges/build-zh.svg" alt="源码构建" height="30"></a>
  <a href="CHANGELOG.md"><img src="docs/badges/changes-zh.svg" alt="版本记录" height="30"></a>
  <a href="https://github.com/QiushanHuang/PromptShelf/issues"><img src="docs/badges/feedback-zh.svg" alt="反馈问题" height="30"></a>
  <a href="docs/ACKNOWLEDGMENTS.md"><img src="docs/badges/credits-zh.svg" alt="许可与致谢" height="30"></a>
  <a href="#english"><img src="docs/badges/english.svg" alt="English" height="30"></a>
</p>
