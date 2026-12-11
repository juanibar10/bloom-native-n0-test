import UIKit
import WebKit
import SafariServices
import Network

/// Bloom iOS container: one WKWebView that shows the existing Bloom frontend from the authorised HTTPS origin.
/// Trust boundary: only that origin may stay inside the view, use the native bridge or obtain camera/microphone.
final class BloomViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private let config = BloomConfig.load()
    private var webView: WKWebView!
    private let recovery = RecoveryView()
    private let splash = UIImageView()
    private let monitor = NWPathMonitor()
    private var online = true
    private var lastReason: RecoveryView.Reason = .server
    private var lastFailedURL: URL?
    private var lastAutoRetry = Date.distantPast
    private var splashRemoved = false

    override func viewDidLoad() {
        super.viewDidLoad()
        let launchColor = UIColor(named: "LaunchBackground") ?? .systemBackground
        view.backgroundColor = launchColor

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1 BloomiOS/\(BloomConfig.containerVersion).\(BloomConfig.containerBuild)"
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let script = WKUserScript(source: Self.bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true)
        configuration.userContentController.addUserScript(script)
        configuration.userContentController.add(self, name: "bloomNative")

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = launchColor
        webView.scrollView.backgroundColor = launchColor
        webView.underPageBackgroundColor = launchColor
        view.addSubview(webView)

        recovery.translatesAutoresizingMaskIntoConstraints = false
        recovery.onRetry = { [weak self] in self?.retry() }
        view.addSubview(recovery)

        splash.image = UIImage(named: "BloomMark")
        splash.contentMode = .center
        splash.backgroundColor = launchColor
        splash.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(splash)

        for item in [webView!, recovery, splash] as [UIView] {
            NSLayoutConstraint.activate([
                item.topAnchor.constraint(equalTo: view.topAnchor),
                item.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                item.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                item.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
        }

        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.pathChanged(satisfied: path.status == .satisfied) }
        }
        monitor.start(queue: DispatchQueue(label: "bloom.path"))
        NotificationCenter.default.addObserver(self, selector: #selector(becameActive), name: UIApplication.didBecomeActiveNotification, object: nil)

        loadOrigin()
        // The splash never blocks: if the page has not finished in 10 s, show whatever state there is.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.removeSplash() }
    }

    deinit { monitor.cancel() }

    // MARK: Loading and recovery

    private func loadOrigin() {
        guard let config else { removeSplash(); recovery.show(.notConfigured); return }
        recovery.hide()
        webView.load(URLRequest(url: config.origin, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 20))
    }

    private func retry() {
        guard let config else { return }
        recovery.hide()
        let target = lastFailedURL.flatMap { config.isSameOrigin($0) ? $0 : nil } ?? config.origin
        webView.load(URLRequest(url: target, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 20))
    }

    private func fail(_ reason: RecoveryView.Reason, url: URL?) {
        lastReason = reason
        lastFailedURL = url
        removeSplash()
        recovery.show(reason)
    }

    private func pathChanged(satisfied: Bool) {
        let wasOnline = online
        online = satisfied
        // Only on the transition offline → online, and never more than once every 5 s: no reload loops.
        if satisfied && !wasOnline && !recovery.isHidden { autoRetry() }
    }

    @objc private func becameActive() {
        if !recovery.isHidden { autoRetry() }
    }

    private func autoRetry() {
        guard Date().timeIntervalSince(lastAutoRetry) > 5 else { return }
        lastAutoRetry = Date()
        recovery.showBusy()
        retry()
    }

    private func removeSplash() {
        guard !splashRemoved else { return }
        splashRemoved = true
        UIView.animate(withDuration: 0.18, animations: { self.splash.alpha = 0 }, completion: { _ in self.splash.removeFromSuperview() })
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "about" { decisionHandler(.allow); return }
        let isMainOrNewWindow = navigationAction.targetFrame == nil || navigationAction.targetFrame?.isMainFrame == true
        if let config, config.isSameOrigin(url) { decisionHandler(.allow); return }
        // blob:/data: documents created by the page itself (never as top-level navigation from elsewhere).
        if (scheme == "blob" || scheme == "data") && !isMainOrNewWindow { decisionHandler(.allow); return }
        // Anything else never replaces Bloom: it goes to the system (Safari view / Mail / Phone) or is dropped.
        if isMainOrNewWindow { openExternal(url) }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame, let http = navigationResponse.response as? HTTPURLResponse, http.statusCode >= 500 {
            decisionHandler(.cancel)
            fail(.server, url: navigationResponse.response.url)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        lastFailedURL = nil
        recovery.hide()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.removeSplash() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { handle(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { handle(error) }

    private func handle(_ error: Error) {
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain, ns.code != NSURLErrorCancelled else { return }
        let failing = (ns.userInfo[NSURLErrorFailingURLErrorKey] as? URL)
        switch ns.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff:
            fail(.offline, url: failing)
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid, NSURLErrorClientCertificateRejected:
            fail(.secure, url: failing)
        default:
            fail(online ? .server : .offline, url: failing)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // iOS reclaimed the web process (memory): reload instead of leaving a blank view. Cookies/session are untouched.
        webView.reload()
    }

    // MARK: WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // target=_blank / window.open: never a second web view. Same origin opens here, the rest goes to the system.
        if let url = navigationAction.request.url {
            if let config, config.isSameOrigin(url) { webView.load(navigationAction.request) } else { openExternal(url) }
        }
        return nil
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        // Camera/microphone only for Bloom's own origin; iOS still asks the person once through its system prompt.
        if let config, config.isSameOrigin(origin) { decisionHandler(.grant) } else { decisionHandler(.deny) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard let config, config.isSameOrigin(frame.securityOrigin) else { completionHandler(); return }
        let alert = UIAlertController(title: "Bloom", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Aceptar", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard let config, config.isSameOrigin(frame.securityOrigin) else { completionHandler(false); return }
        let alert = UIAlertController(title: "Bloom", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "Aceptar", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        completionHandler(nil)
    }

    // MARK: Native bridge (deliberately tiny; origin-checked on every message)

    private static func bridgeScript() -> String {
        let version = BloomConfig.containerVersion, build = BloomConfig.containerBuild
        return """
        (function () {
          if (window.BloomNative) return;
          var info = Object.freeze({ platform: 'ios', container: '\(version)', build: '\(build)', capabilities: Object.freeze(['openExternal']) });
          var api = Object.freeze({
            info: info,
            openExternal: function (url) {
              if (typeof url === 'string' && url.length <= 2048 && /^https:\\/\\//i.test(url)) {
                window.webkit.messageHandlers.bloomNative.postMessage({ action: 'openExternal', url: url });
              }
            }
          });
          Object.defineProperty(window, 'BloomNative', { value: api, enumerable: false });
        })();
        """
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let config, message.frameInfo.isMainFrame, config.isSameOrigin(message.frameInfo.securityOrigin),
              let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
        switch action {
        case "openExternal":
            if let text = body["url"] as? String, text.count <= 2048, let url = URL(string: text), url.scheme?.lowercased() == "https" { openExternal(url) }
        default:
            break // unknown actions are ignored
        }
    }

    // MARK: Opening links outside Bloom

    private func openExternal(_ url: URL) {
        switch url.scheme?.lowercased() {
        case "https", "http":
            guard url.host?.isEmpty == false, presentedViewController == nil else { return }
            let safari = SFSafariViewController(url: url)
            safari.dismissButtonStyle = .close
            present(safari, animated: true)
        case "mailto", "tel", "sms":
            UIApplication.shared.open(url)
        default:
            break
        }
    }
}
