import AppKit
import PDFKit
import WebKit

/// Dynamic XFA forms → ordinary PDF.
///
/// A dynamic XFA form keeps its pages in an XML template; PDFKit and most readers only show its
/// "please wait" page. The bundled pdf.js lays the form out with its filled-in data inside an
/// off-screen WKWebView (the page in Resources/xfa, shared with the Windows app), and each form
/// page is captured as a vector PDF page. The web view can load nothing but the bundled files
/// and the chosen PDF: no network.
enum XFARenderer {
    struct Outcome: Sendable {
        let pages: Int
        /// Fields whose text did not fit even after shrinking.
        let overflowing: Int
    }

    enum Kind { case none, staticForm, dynamic }

    static func kind(_ url: URL) -> Kind {
        guard let result = try? BelgeCore.run(["xfa-kind", url.path]) else { return .none }
        return result.status == 0 ? .dynamic : result.status == 4 ? .staticForm : .none
    }

    static var resources: URL? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("xfa"),
              FileManager.default.fileExists(atPath: url.appendingPathComponent("xfa-print.html").path) else { return nil }
        return url
    }

    /// Renders the form to `output`. Call from a background thread; the web view runs on the main one.
    static func render(_ url: URL, to output: URL, resources: URL? = XFARenderer.resources) throws -> Outcome {
        guard let resources else {
            throw AppError.message("XFA bileşeni uygulama paketinde bulunamadı. Uygulamayı yeniden yükleyin.")
        }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: Result<Outcome, Error> = .failure(AppError.message("XFA formu çizilemedi."))
        Task { @MainActor in
            do {
                result = .success(try await XFASession(source: url, resources: resources).run(output: output))
            } catch {
                result = .failure(error)
            }
            done.signal()
        }
        done.wait()
        return try result.get()
    }

    static func convert(_ urls: [URL], progress: ProgressReporter) -> [ResultItem] {
        urls.enumerated().map { i, url in
            progress(Double(i) / Double(max(urls.count, 1)), "Form çiziliyor: \(url.lastPathComponent)")
            guard kind(url) != .none else {
                return ResultItem(title: url.lastPathComponent, detail: "Bu PDF bir XFA formu değil; zaten normal bir PDF.", success: false)
            }
            let out = Output.uniqueFile(in: Output.directory(for: url), base: Output.baseName(url) + " - normal", ext: "pdf")
            do {
                let outcome = try render(url, to: out)
                var detail = "\(outcome.pages) sayfa · \(formatBytes(fileSize(out)))"
                if outcome.overflowing > 0 { detail += " · \(outcome.overflowing) alanda metin kutusuna sığmadı, kontrol edin" }
                return ResultItem(title: out.lastPathComponent, detail: detail, url: out)
            } catch {
                try? FileManager.default.removeItem(at: out)
                return ResultItem(title: url.lastPathComponent, detail: error.localizedDescription, success: false)
            }
        }
    }
}

/// One conversion: serves the bundled page and the PDF through a private URL scheme, waits for the
/// page to report that the form is drawn, then captures each page.
@MainActor
private final class XFASession: NSObject, WKURLSchemeHandler, WKScriptMessageHandler {
    private static let scheme = "belge"
    private let source: URL
    private let resources: URL
    private var report: CheckedContinuation<[String: Any], Error>?
    private var window: NSWindow?

    init(source: URL, resources: URL) {
        self.source = source
        self.resources = resources
    }

    func run(output: URL) async throws -> XFARenderer.Outcome {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(self, forURLScheme: Self.scheme)
        configuration.userContentController.add(self, name: "belge")
        // Second lock on the network, next to the page's own Content-Security-Policy.
        let rules = "[" + ["http", "https", "ws", "wss", "ftp"].map { #"{"trigger":{"url-filter":"^\#($0):"},"action":{"type":"block"}}"# }.joined(separator: ",") + "]"
        if let list = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "belge-offline", encodedContentRuleList: rules) {
            configuration.userContentController.add(list)
        }
        let frame = CGRect(x: 0, y: 0, width: 900, height: 1200)
        let webView = WKWebView(frame: frame, configuration: configuration)
        // An off-screen window keeps WebKit laying out and running timers at full speed.
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderBack(nil)
        self.window = window
        defer {
            configuration.userContentController.removeScriptMessageHandler(forName: "belge")
            window.orderOut(nil)
            self.window = nil
        }

        let name = source.lastPathComponent
        let message: [String: Any] = try await withCheckedThrowingContinuation { continuation in
            report = continuation
            webView.load(URLRequest(url: URL(string: "\(Self.scheme)://app/xfa-print.html?src=source.pdf&unit=px")!))
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in
                self?.finish(.failure(AppError.message("\"\(name)\" çizilirken zaman aşımı oluştu.")))
            }
        }
        let detail = message["detail"] as? String ?? ""
        guard message["state"] as? String == "ready" else {
            switch detail {
            case "not-xfa": throw AppError.message("\"\(name)\" bir XFA formu değil; zaten normal bir PDF.")
            case "locked": throw AppError.locked(name)
            case "open": throw AppError.cannotOpen(name)
            default: throw AppError.message("\"\(name)\" içindeki XFA formu çizilemedi.")
            }
        }
        let overflowing = Int(detail.split(separator: ":").last ?? "") ?? 0

        let script = "[...document.querySelectorAll('.sheet')].map(s => { const r = s.getBoundingClientRect(); return [r.left + scrollX, r.top + scrollY, r.width, r.height]; })"
        guard let boxes = try await webView.evaluateJavaScript(script) as? [[Double]], !boxes.isEmpty else {
            throw AppError.noPages
        }
        let document = PDFDocument()
        for box in boxes where box.count == 4 {
            let capture = WKPDFConfiguration()
            capture.rect = CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
            let data = try await webView.pdf(configuration: capture)
            guard let page = PDFDocument(data: data)?.page(at: 0) else { continue }
            document.insert(page, at: document.pageCount)
        }
        guard document.pageCount > 0 else { throw AppError.noPages }
        document.documentAttributes = [PDFDocumentAttribute.creatorAttribute: PDFEngine.creator,
                                       PDFDocumentAttribute.titleAttribute: Output.baseName(source)]
        guard document.write(to: output) else { throw AppError.cannotWrite(output.lastPathComponent) }
        return XFARenderer.Outcome(pages: document.pageCount, overflowing: overflowing)
    }

    private func finish(_ result: Result<[String: Any], Error>) {
        guard let report else { return }
        self.report = nil
        report.resume(with: result)
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { finish(.success(body)) }
    }

    // MARK: WKURLSchemeHandler

    private static let types: [String: String] = [
        "html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8", "mjs": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8", "wasm": "application/wasm", "pdf": "application/pdf",
        "ttf": "font/ttf", "otf": "font/otf", "json": "application/json",
    ]

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let file: URL
        if path == "source.pdf" {
            file = source
        } else {
            // Only files inside the bundled folder.
            let candidate = resources.appendingPathComponent(path).standardizedFileURL
            guard candidate.path.hasPrefix(resources.standardizedFileURL.path + "/") else {
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            file = candidate
        }
        guard let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let type = Self.types[file.pathExtension.lowercased()] ?? "application/octet-stream"
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": type, "Content-Length": String(data.count), "Access-Control-Allow-Origin": "*"])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
