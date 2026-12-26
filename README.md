<p align="center">
  <img src="docs/images/icon.png" width="76" alt="">
</p>

<h1 align="center">PromptShelf</h1>

<p align="center">
  <strong>Find and copy a saved prompt without leaving the app you’re writing in.</strong><br>
  从 Mac 刘海或菜单栏取用提示词，在同一个工作台里写作、分类和复用。
</p>

<p align="center">
  <a href="#english">English</a> · <a href="#中文">简体中文</a> ·
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/tag/v0.12.5">v0.12.5</a> ·
  macOS 14+ · Apple Silicon · <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.5/PromptShelf-0.12.5-macos-arm64.dmg"><strong>Download DMG · 下载安装包</strong></a>　·　
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.5/PromptShelf-0.12.5-macos-arm64.zip">ZIP</a>　·　
  <a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.5/SHA256SUMS.txt">SHA-256</a>　·　
  <a href="docs/releases/v0.12.5.md">What’s new · 更新说明</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/notch-tour.png">
    <img src="docs/images/notch-tour.gif" width="100%" alt="PromptShelf tour. Hover to preview, search for U3 and copy it, edit a prompt, then adjust notch motion. 悬停预览、搜索 U3 并复制、原地编辑和调整刘海动效。">
  </picture>
  <br>
  <sub>Illustrated tour · 功能演示　<a href="docs/images/notch-tour.png">Still image · 静态图</a>　·　<a href="#screens">Screenshots · 实际界面</a>　·　<a href="https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.5/Starter.json">12 sample prompts · 12 条示例</a></sub>
</p>

## English

PromptShelf keeps your prompts on your Mac. Use **⇧⌘P** or the menu bar on any display. On a MacBook with a notch, hover at its lower edge to browse without taking keyboard focus. The interface is in **Simplified Chinese**. No account or AI service is required.

### Try it with one prompt

The [download][dmg] is ad-hoc signed and has not been notarized by Apple. Check its [SHA-256][sums] before opening. See [Apple’s guidance][apple-en] or [build from source](docs/BUILD.md).

1. Open the DMG, drag **PromptShelf** into **Applications**, then launch it. Choose **新建提示词** to write your own prompt. To follow the demo, click **导入**, select [Starter.json][starter] and keep **保留原分类与置顶** checked.
2. With the samples loaded, press **⇧⌘P**, type `U3`, and press **Return**. Paste with **⌘V**. The English template still contains `{{Prompt}}`.
3. To fill that placeholder for one use, open **工作台**, find `U3` and choose **填写变量** or the **{ }** button. Enter your text and choose **复制填好的正文**. The saved template stays intact.

**Updating from 0.12.0?** Quit PromptShelf and replace the app in Applications. Your library stays in place. [Upgrade notes and backup steps](docs/releases/v0.12.5.md#upgrade)

### From the notch to the workbench

| Task | How |
| --- | --- |
| Read before copying | Hover over a title at the notch. Scroll with the wheel or trackpad. The preview follows the row where you stop. Click inside to keep the panel open. |
| Copy by position | With the notch panel focused, press **⌘1–5** for the numbered matches. In the quick panel use **↑ ↓** and **Return**. |
| Edit several short prompts | In **工作台**, press **⌘2** for **浏览**. Edit titles and bodies in place. Changes save automatically. |
| Write a longer template | Press **⌘1** for the split editor, Markdown preview and focus mode. Incomplete entries stay in **草稿**. |
| Organize a collection | Use **批量归类** to move several prompts. Undo the last move in the same session. Keep links, tools, skills and notes in **资料库**. |

In **设置 → 快速调用**, change the global shortcut or choose hover, click or off for the notch. **灵动岛动画** lets you preview four motion presets, tune your own or turn animation off. [See the controls](docs/images/motion-light.png)

**Data and permissions.** Copying needs no Accessibility access. **⇧Return** uses it for automatic paste. The local library lives at `~/Library/Application Support/PromptShelf/promptly.sqlite`. JSON exports include saved prompts and folders. Use **设置 → 完整备份与恢复** to keep drafts and reference records too.

## 中文

写东西时，按 **⇧⌘P** 搜索，回车复制。想先看看正文，把鼠标停在 MacBook 刘海下沿，滑到需要的那条即可。没有刘海的显示器也能用菜单栏和快捷键。提示词保存在本机，无需账号或模型密钥。

### 第一次使用

[安装包][dmg] 适用于搭载 Apple 芯片、运行 macOS 14 或更高版本的 Mac。界面为简体中文。安装包使用临时签名，未经 Apple 公证，请先[核对 SHA-256][sums]。若系统拦截，可查看 [Apple 的说明][apple-zh]，也可[从源码构建](docs/BUILD.md#本地构建)。

1. 将 **PromptShelf** 拖入「应用程序」并打开。首次启动是空库，可以点「新建提示词」，或通过「导入」选择 [Starter.json][starter]，勾选「保留原分类与置顶」。
2. 导入示例后，按 **⇧⌘P**，输入 `U3`，回车复制「改写提示词，只返回新版」。按 **⌘V** 粘贴，英文模板里仍保留 `{{Prompt}}`。
3. 只想替换这一次的内容，可以在「工作台」找到 `U3`，点「填写变量」或 **{ }**，输入原文后点「复制填好的正文」。下次打开，模板仍是原样。

**从 0.12.0 升级**　退出旧版，用新版替换「应用程序」中的 PromptShelf 即可。原库继续沿用，无需重新导入。[查看升级与备份步骤](docs/releases/v0.12.5.md#升级)

### 平时怎么用

| 想做的事 | 操作 |
| --- | --- |
| 先看正文再复制 | 悬停展开刘海，滚轮和触控板都能上下滑。滑动时预览收起，停下后显示指针所在行。点面板内部可保持展开。 |
| 快速复制某一条 | 点击刘海面板后按 **⌘1–5** 复制对应编号。快捷面板里用 **↑ ↓** 选择，按 **回车** 复制。 |
| 连续修改短提示词 | 工作台按 **⌘2** 进入「浏览」，直接修改标题和正文，自动保存。 |
| 写长文和模板 | **⌘1** 切到「分栏」，可预览 Markdown、专注编辑。未写完的内容保留在草稿里。 |
| 整理分类和资料 | **⌘F** 筛选当前列表，**⌘K** 全局查找。「批量归类」支持撤销本次会话的上一次移动。工具、技能和网页可收进「资料库」。 |

在「设置 → 快速调用」中修改全局快捷键，或将灵动岛设为悬停展开、点击展开、关闭。打开「灵动岛动画」可以重播预览、选择四种预设、微调回弹和时长，或关闭动画。[查看动效设置](docs/images/motion-dark.png)

**数据与权限**　普通复制无需辅助功能权限，**⇧回车** 自动粘贴时才需要。JSON 导出包含已保存的提示词和分类。如需保留草稿和资料库记录，请用「设置 → 完整备份与恢复 → 整库备份」。

<details>
<summary>Keyboard shortcuts · 快捷键速查</summary>

| Where · 位置 | Keys · 按键 | Action · 操作 |
| --- | --- | --- |
| Anywhere · 全局 | ⇧⌘P | Open the quick panel · 唤出快捷面板 |
| Quick panel or focused notch · 快捷面板或已聚焦的刘海 | ↑ ↓ / ↵ / Esc | Select, copy, close · 选择、复制、收起 |
| Quick panel or focused notch · 快捷面板或已聚焦的刘海 | ⇧↵ | Copy and paste into the previous app · 复制并粘贴到原应用 |
| Notch · 刘海 | ⌘1–5 | Copy a numbered result · 复制对应编号 |
| Workbench · 工作台 | ⌘1 / ⌘2 | Split editor / card view · 分栏 / 浏览 |
| Workbench · 工作台 | ⌘F / ⌘K | Filter this list / search everywhere · 筛选列表 / 全局查找 |
| Workbench · 工作台 | ⌘N / ⌘↵ | New prompt / copy body · 新建提示词 / 复制正文 |

</details>

<a id="screens"></a>

## Screenshots · 实际界面

| Notch · 刘海快取 | Quick panel · 快捷面板 |
| :---: | :---: |
| <img src="docs/images/notch.jpg" width="360" alt="Notch results with category filters and numbered shortcuts · 分类和编号快捷键"> | <img src="docs/images/launcher.jpg" width="500" alt="Search results with the selected prompt in full · 搜索与正文预览"> |

**Browse and edit in place · 连续浏览与原地编辑**

![Workbench with compact editable prompts, nested folders and copy buttons · 工作台内的多级分类和可编辑卡片](docs/images/browse.jpg)

<details>
<summary>Split editor, batch moves and motion settings · 分栏编辑、批量归类与动效设置</summary>

![Split editor with folder, tags and Markdown controls · 分栏编辑](docs/images/editor.jpg)

![Move selected prompts to one folder · 批量归类](docs/images/organize.jpg)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/motion-dark.png">
    <img src="docs/images/motion-light.png" width="520" alt="Four motion presets, custom timing and replay · 展开、收起、回弹和悬停时间">
  </picture>
</p>
</details>

Screenshots use sample data. The [starter library][starter] has 12 prompts. 截图使用演示数据。示例库含 12 条提示词，「常用指令」和「项目工作流」会在刘海里显示为快捷分类，其他分类可从「全库」访问。

[Build and test · 构建与测试](docs/BUILD.md) · [Changelog · 版本记录](CHANGELOG.md) · [Report an issue · 反馈问题](https://github.com/QiushanHuang/PromptShelf/issues)

Based on [Promptly](https://github.com/nabobery/Promptly) by Avinash Changrani. 基于 Promptly 开发，沿用 [MIT 许可](LICENSE)。[Credits · 致谢](docs/ACKNOWLEDGMENTS.md)

[dmg]: https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.5/PromptShelf-0.12.5-macos-arm64.dmg
[sums]: https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.5/SHA256SUMS.txt
[starter]: https://github.com/QiushanHuang/PromptShelf/releases/download/v0.12.5/Starter.json
[apple-en]: https://support.apple.com/en-us/102445
[apple-zh]: https://support.apple.com/zh-cn/102445
