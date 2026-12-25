// Standalone WKWebView integration fixture, outside the app target.
// Run using scripts/benchmarks/workspace.sh <built-html> <row-count> [script.js].
// It never connects to a user's database, settings, network or pasteboard.
import AppKit
import WebKit

@MainActor
final class Bench: NSObject, WKNavigationDelegate {
    let window = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
        styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false
    )
    private var web: WKWebView!
    private let script: String

    init(page: URL, count: Int, script: String) throws {
        self.script = script
        super.init()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let js = try String(contentsOfFile: "scripts/benchmarks/fixture.js", encoding: .utf8)
        let source = "window.fixtureCount = \(count);\n" + js
        config.userContentController.addUserScript(WKUserScript(
            source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true
        ))
        web = WKWebView(frame: window.contentLayoutRect, configuration: config)
        web.navigationDelegate = self
        window.title = "PromptShelf · 本地样例测试 (\(count))"
        window.contentView = web
        window.center()
        window.orderFrontRegardless()
        web.loadFileURL(page, allowingReadAccessTo: page)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
            switch result {
            case .success(let output):
                if let output = output as? String {
                    Swift.print(output)
                    exit(0)
                }
                exit(2)
            case .failure(let error):
                FileHandle.standardError.write(Data("\(error)\n".utf8))
                exit(1)
            }
        }
    }
}

@main struct RunWorkspace {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let page = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
        let source = try String(contentsOfFile: CommandLine.arguments[3], encoding: .utf8)
        let bench = try Bench(page: page, count: Int(CommandLine.arguments[2]) ?? 100, script: source)
        DispatchQueue.main.asyncAfter(deadline: .now() + 150) { exit(124) }
        withExtendedLifetime(bench) { app.run() }
    }
}
