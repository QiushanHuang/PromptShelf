# Build PromptShelf · 本地构建

[English](#requirements) · [简体中文](#本地构建) · [README](../README.md)

## Requirements

Use an Apple Silicon Mac and a full Xcode installation with the macOS 26 SDK or newer. The app targets macOS 14 and uses Liquid Glass on macOS 26 and later. Version 0.13.0 was built with Xcode 27.3. The editable web workspace uses Node.js 24 and npm 11.

### Run the app

Clone the repository, open `Promptly.xcodeproj`, select the **Promptly** scheme and run it on **My Mac**. The internal target name is retained from the upstream project. For local development, use **Sign to Run Locally**.

Swift package sources and the compiled workspace are included in the repository. A native build needs neither a package fetch nor an npm install. The website in `prototypes/workspace` is the source for the editor embedded in WKWebView.

### Edit the workspace

Run from the repository root.

```sh
(cd prototypes/workspace && npm ci && npm test)
./scripts/build-workspace.sh
```

The script type-checks the TypeScript, builds a self-contained HTML file, adds the content security policy and regenerates the frontend license notices. Commit the generated files with source changes. The standalone browser preview uses sample data and does not connect to the Mac database.

### Test

```sh
xcodebuild test -scheme Promptly -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -only-testing:PromptlyTests -derivedDataPath build/integration \
  -enableCodeCoverage YES CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO
python3 scripts/verify-local-membership.py
```

The Debug XCTest host uses a temporary database. Some tests create native windows and need a logged-in graphical session. Keep the test Mac available for focus-sensitive cases. UI smoke tests are separate and use the **Promptly-UI** scheme in the **UITesting** configuration.

Add `-testLanguage en` or `-testLanguage zh-Hans` to the test invocation to run the same suite in each language. `WorkspaceLanguageTests` runs the bundled workbench with a nonpersistent WebKit data store and an in-memory database. It checks both starter archives, live switching, text selection, settings persistence and layout at different widths.

### Interface language

The native setting uses `system`, `en` or `zh-Hans`. App-owned strings are paired at the point of use with `L10n.text` in Swift and `t` in the workbench. `AppLanguage.swift` resolves the preference once per change. The workbench receives the result before first render and listens for subsequent revisions without remounting the editor. Keep persisted data, command IDs, keyboard shortcuts and accessibility identifiers independent of translated labels.

### Make distribution files

```sh
./scripts/package.sh
(cd outputs && shasum -a 256 -c SHA256SUMS.txt)
```

This builds the local sources and the checked-in workspace, strips local object-file paths, applies an ad-hoc signature and creates an arm64 ZIP and a read-only DMG. The script checks the app's resources and the resulting archives. It does not upload builds or use a Developer ID certificate.

To test with a throwaway library, quit other copies first and provide an explicit database location. This changes only the database location, not the app's user preferences.

```sh
scratch="$(mktemp -d)"
ditto -x -k outputs/PromptShelf-0.13.0-macos-arm64.zip "$scratch"
open -n -a "$scratch/PromptShelf.app" --env "PROMPTLY_DATABASE_PATH=$scratch/test.sqlite"
```

### Source map

| Directory | Responsibility |
| --- | --- |
| `Promptly/Features/Notch` | Camera geometry, pointer timing, filtering and adjacent preview |
| `Promptly/Features/Launcher` | Search results, selection, keyboard handling and copy |
| `Promptly/Features/Workspace` | Main-frame bridge, draft recovery, organization and refresh coordination |
| `Promptly/Core` | GRDB migrations, FTS5, import, export, clipboard and shortcuts |
| `prototypes/workspace/src` | React editor, browsing surface, local references and settings |
| `PromptlyTests`, `prototypes/workspace/tests` | Native and frontend regression tests |
| `scripts/benchmarks` | Optional synthetic fixtures. Host process counters exclude WebContent and WindowServer. |

### README animation

Run `./scripts/render-prompt-tour.sh` on macOS with Xcode and ImageMagick 7. The Swift renderer uses the application icon and the [English](../examples/Starter.en.json) and [Chinese](../examples/Starter.json) samples to draw four scenes at twice the output resolution. It never opens the local prompt database. The script checks the first and last frames before and after encoding.

Each 1440 × 324 GIF loops every 16.56 seconds. Motion runs at 25 fps. Repeated frames share a longer delay. The PNG is the first frame and serves as the static alternative. Both language pairs live in [docs/images](images). Run `node scripts/render-readme-badges.mjs` to refresh the [navigation badges](badges) and version number.

## 本地构建

1. 使用 Apple 芯片 Mac 和含 macOS 26 或更新 SDK 的 Xcode。打开 `Promptly.xcodeproj`，选 **Promptly** 和 **My Mac**，本机签名选 **Sign to Run Locally**。
2. 仓库包含 Swift 依赖的运行时代码和编译好的工作台。只改 Swift 时可以直接在 Xcode 里运行。
3. 修改工作台时，使用 Node.js 24、npm 11。按上面的 **Edit the workspace** 执行，连同单文件 HTML 和开源声明一起更新。
4. 执行 **Test** 中的测试命令。分别加上 `-testLanguage zh-Hans` 和 `-testLanguage en` 验证两种语言。原生窗口测试需要已登录的图形会话。
5. 运行 `./scripts/package.sh`。在 `outputs` 获取临时签名的 ZIP、DMG、中英文示例库和 SHA-256 校验值。

运行 `./scripts/render-prompt-tour.sh` 可生成两套 README 横幅，需要 Xcode 和 ImageMagick 7。脚本只读取项目图标和公开示例，输出循环 GIF 与静态 PNG，并在编码前后检查首尾画面。使用 `node scripts/render-readme-badges.mjs` 生成导航和版本徽标。

公开版使用独立的应用标识 `studio.qiushan.PromptShelf` 与数据目录。迁移已有库前请先完整备份。JSON 用于转移已保存的提示词和分类，完整数据库备份还包括草稿和资料。
