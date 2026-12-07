//
//  CloudGameView.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import SwiftUI
import WebKit

struct CloudGameView: View {
    @State private var browser: CloudGameBrowser

    fileprivate init(browser: CloudGameBrowser) {
        _browser = State(initialValue: browser)
    }

    var body: some View {
        CloudGameWebView(webView: browser.webView)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if let error = browser.loadError {
                    ContentUnavailableView {
                        Label("无法加载云原神", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("重试", action: browser.loadGame)
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
                } else if browser.isLoading {
                    ProgressView("正在加载云原神…")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .allowsHitTesting(false)
                }
            }
            .task { browser.loadIfNeeded() }
    }
}

private struct CloudGameWebView: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView { webView }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

@MainActor
@Observable
fileprivate final class CloudGameBrowser: NSObject, WKNavigationDelegate {
    private static let gameURL = URL(string: "https://ys.mihoyo.com/cloud/#/")!

    let webView: WKWebView
    private(set) var isLoading = true
    private(set) var loadError: String?
    private var hasRequestedPage = false

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
    }

    func loadIfNeeded() {
        guard !hasRequestedPage else { return }
        loadGame()
    }

    func loadGame() {
        hasRequestedPage = true
        loadError = nil
        isLoading = true
        webView.load(URLRequest(url: Self.gameURL))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        showFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        showFailure(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isLoading = false
        loadError = "网页进程已关闭，请重新加载。"
    }

    private func showFailure(_ error: any Error) {
        let failure = error as NSError
        if failure.domain == NSURLErrorDomain, failure.code == NSURLErrorCancelled { return }
        isLoading = false
        loadError = error.localizedDescription
    }
}

@MainActor
final class CloudGameWindowController: NSWindowController, NSWindowDelegate {
    private let browser = CloudGameBrowser()
    private let onClose: (WKWebView) -> Void

    var webView: WKWebView { browser.webView }

    init(onClose: @escaping (WKWebView) -> Void) {
        self.onClose = onClose
        let initialSize = NSSize(width: 960, height: 540)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)
        window.title = "云·原神"
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        let hostingView = NSHostingView(rootView: CloudGameView(browser: browser))
        // 由窗口管理尺寸，避免 WKWebView 的初始零尺寸覆盖窗口大小。
        hostingView.sizingOptions = []
        window.contentView = hostingView
        window.contentMinSize = NSSize(width: 640, height: 360)
        window.setContentSize(initialSize)
        window.center()
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func windowWillClose(_ notification: Notification) {
        webView.stopLoading()
        onClose(webView)
    }
}

#Preview {
    CloudGameView(browser: CloudGameBrowser())
}
