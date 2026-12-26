# Credits and licenses · 来源与许可

PromptShelf is a derivative of [Promptly](https://github.com/nabobery/Promptly/tree/e432e0d38346ef8dc30c7561b81781f7731944c2) by Avinash Changrani. The MIT grant and upstream copyright remain in [LICENSE](../LICENSE). This repository starts with an independent public source snapshot. The original Xcode project, module and test names are retained so existing references remain valid.

公开版在 Promptly 的基础上增加了刘海入口、悬停预览、连续浏览和长文编辑工作台、草稿恢复、资料库、批量归类以及检索优化。感谢原作者及以下开源项目。

| Dependency | Source | Included here |
| --- | --- | --- |
| GRDB.swift | [7.9.0](https://github.com/groue/GRDB.swift/tree/aa0079aeb82a4bf00324561a40bffe68c6fe1c26) | Swift sources, SQLite shim, privacy manifest and [license](../Vendor/GRDB/LICENSE) |
| KeyboardShortcuts | [2.4.0](https://github.com/sindresorhus/KeyboardShortcuts/tree/1aef85578fdd4f9eaeeb8d53b7b4fc31bf08fe27) | Runtime sources, localizations and [license](../Vendor/KeyboardShortcuts/license). PromptShelf adds an in-process language override for recorder labels and shortcut conflict alerts in `Utilities.swift`. |
| DynamicNotchKit | [1.1.0](https://github.com/mrkai77/DynamicNotchKit/tree/cd0b3e52d537db115ad3a9d89601f20e0bee8d27) | The [NotchShape](../Vendor/DynamicNotchKit/Sources/DynamicNotchKit/Views/NotchShape.swift) component and [license](../Vendor/DynamicNotchKit/LICENSE) |

The local SwiftPM manifests omit upstream test targets and optional documentation tooling. [Clipy](https://github.com/Clipy/Clipy) informed the snippet workflow. No Clipy code or artwork is included.

The editor uses React, shadcn/ui, Radix, Lucide, Tailwind CSS and other packages listed in the [lockfile](../prototypes/workspace/package-lock.json). The app bundles the [native notices](../Promptly/Resources/OPEN_SOURCE_NOTICES.txt) and [workspace notices](../Promptly/Resources/WORKSPACE_NOTICES.txt).
