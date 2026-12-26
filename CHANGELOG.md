# Releases · 版本记录

## [0.13.0](https://github.com/QiushanHuang/PromptShelf/releases/tag/v0.13.0) · 2026-12-26

**English and Simplified Chinese · 中英双语**

- Select the interface language in the workbench or native settings. The same preference controls the notch, Quick Panel, editors, folders, references, alerts, keyboard recorder and accessibility labels.
- Switch while editing without reloading the document. Existing prompts, user-defined names and tags retain their original text.
- Search commands in either language and import [English](examples/Starter.en.json) or [Chinese](examples/Starter.json) examples. Each library contains 12 prompts with independent IDs.
- The [README](README.md) now presents English first and Chinese second, with linked badges, localized animated tours and screenshots. [Release notes and upgrade instructions](docs/releases/v0.13.0.md)

在工作台或原生设置中切换简体中文、英语或跟随系统，当前文档与文字选区会保留。快速查找支持两种语言的命令。新增英文示例库，与原有中文示例可同时导入。项目首页按英文在前、中文在后重排，配有可点击徽标和两套动画。[中文更新说明与升级步骤](docs/releases/v0.13.0.md#中文)

## [0.12.5](https://github.com/QiushanHuang/PromptShelf/releases/tag/v0.12.5) · 2026-12-26

**Notch scrolling and motion · 刘海滚动与动效**

Hover to open, scroll without clicking, and pause on a row to read it. The workbench now has a live motion preview and four presets. [Release notes and upgrade steps](docs/releases/v0.12.5.md)

悬停展开后可直接滚动，停稳后显示指针所在行的正文。工作台新增四种动效预设、实时预览和自定义参数。[更新说明与升级步骤](docs/releases/v0.12.5.md#中文)

This public update includes the following local builds since 0.12.0. 从 0.12.0 可直接升级到 0.12.5，中间各版为本地迭代。

| Version · 版本 | Changes | 更新内容 |
| --- | --- | --- |
| 0.12.5 · 21 | Pause previews while scrolling. Resolve the final row even under a stationary pointer. | 滚动期间暂停换卡，修复相邻行的悬停区域重叠和停下后显示旧正文的问题。 |
| 0.12.4 · 20 | Keep wheel and trackpad input inside the glass contour, including gaps between controls. | 修复滚动穿透到后方窗口的问题，保留透明圆角外侧的点击穿透。 |
| 0.12.3 · 19 | Forward vertical gestures over the header to the list. Keep horizontal topic scrolling independent. | 在刘海入口、搜索框和分类栏上也能上下滚动，分类标签仍可横向滑动。 |
| 0.12.2 · 18 | Add four presets, custom timing, bounce, hover delay and an animation-off option. | 新增轻快、顺滑、柔弹、灵动，可调展开、收起、回弹与悬停等待，也可关闭动画。 |
| 0.12.1 · 17 | Animate the contour from the notch, support interrupted transitions and respect Reduce Motion. | 面板从刘海展开，途中可以平滑折返，支持系统减弱动态效果。 |

The [README](README.md) now includes an illustrated loop, a still alternative and a walkthrough using the sample library. 项目首页新增循环演示、静态图和示例库上手步骤。

## [0.12.0](https://github.com/QiushanHuang/PromptShelf/releases/tag/v0.12.0)

First public macOS release · 首个公开版本

- Open from the notch, menu bar or a configurable global shortcut. Hover to read long prompts without losing keyboard focus.
- Edit cards in place, switch to a split editor, fill template variables and recover incomplete drafts.
- Search Chinese text and short codes. Keep a category filter while switching from the notch to the full quick panel.
- Preview imports, move saved prompts in batches and undo the last move. Copying leaves the last edit time intact.
- Skip unchanged full-text index entries on metadata writes. Reduce the number of active editors in large libraries.
- The public app starts with an empty local database. A separate sample file contains twelve prompts. The UI is in Simplified Chinese.

公开版包含刘海悬停预览、菜单栏检索、连续浏览、分栏编辑、变量填写、草稿恢复和本地资料库。导入前可预览，批量归类支持撤销。复制不再改变最近编辑时间。

**Apple Silicon · macOS 14+**

Ad-hoc signed, without Apple notarization. 临时签名，未经 Apple 公证。请在安装前核验校验值。
