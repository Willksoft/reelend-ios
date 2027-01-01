import UIKit
import WebKit

let inicio = URL(string: "https://srv2322831.hstgr.cloud/")!

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = PanelViewController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

/// El panel a pantalla completa. Los enlaces a otros sitios se abren en Safari.
final class PanelViewController: UIViewController {
    private var web: WKWebView!
    private let aviso = UIStackView()
    private var descargas: [ObjectIdentifier: URL] = [:]

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        let fondo = UIColor(named: "Fondo")
        view.backgroundColor = fondo

        let config = WKWebViewConfiguration()
        // El panel ya sabe que está instalado y no ofrece instalarse otra vez.
        config.userContentController.addUserScript(WKUserScript(
            source: "Object.defineProperty(navigator, 'standalone', { get: () => true });",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(self, name: "vibrar")
        config.userContentController.addScriptMessageHandler(PuenteBinance(self), contentWorld: .page, name: "binance")
        web = WKWebView(frame: view.bounds, configuration: config)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.isOpaque = false
        web.backgroundColor = fondo
        web.scrollView.backgroundColor = fondo
        web.scrollView.bounces = false // el panel tiene su propio «desliza para actualizar»
        web.allowsBackForwardNavigationGestures = true
        web.navigationDelegate = self
        web.uiDelegate = self
        view.addSubview(web)

        let texto = UILabel()
        texto.text = "No se pudo conectar con Reelend.\nRevisa tu conexión a internet."
        texto.numberOfLines = 0
        texto.textAlignment = .center
        texto.font = .preferredFont(forTextStyle: .body)
        texto.adjustsFontForContentSizeCategory = true
        let boton = UIButton(configuration: .borderedProminent(), primaryAction: UIAction(title: "Reintentar") { [weak self] _ in self?.cargar() })
        boton.tintColor = UIColor(red: 1, green: 0.18, blue: 0.43, alpha: 1)
        aviso.addArrangedSubview(texto)
        aviso.addArrangedSubview(boton)
        aviso.axis = .vertical
        aviso.alignment = .center
        aviso.spacing = 20
        aviso.isHidden = true
        aviso.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(aviso)
        NSLayoutConstraint.activate([
            aviso.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            aviso.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            aviso.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
        ])
        cargar()
    }

    private func cargar() {
        aviso.isHidden = true
        web.isHidden = false
        web.load(URLRequest(url: web.url ?? inicio, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    private func fallo(_ error: Error) {
        let e = error as NSError
        // Cancelada por otra navegación, o convertida en descarga: no es un fallo de red.
        if e.code == NSURLErrorCancelled || e.domain == "WebKitErrorDomain" { return }
        web.isHidden = true
        aviso.isHidden = false
    }

    private func preguntar(_ mensaje: String, cancelable: Bool) async -> Bool {
        guard presentedViewController == nil else { return false }
        return await withCheckedContinuation { respuesta in
            let alerta = UIAlertController(title: nil, message: mensaje, preferredStyle: .alert)
            if cancelable {
                alerta.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in respuesta.resume(returning: false) })
            }
            alerta.addAction(UIAlertAction(title: "Aceptar", style: .default) { _ in respuesta.resume(returning: true) })
            present(alerta, animated: true)
        }
    }
}

/// Vibración que pide el panel (server/gateway/static/tirar.js): "tope" al llegar al punto y "listo" al terminar.
extension PanelViewController: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        if message.body as? String == "listo" {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }
}

extension PanelViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload { return .download }
        guard let url = action.request.url, action.targetFrame?.isMainFrame ?? true,
              ["http", "https", "mailto"].contains(url.scheme), url.host != inicio.host else { return .allow }
        await UIApplication.shared.open(url)
        return .cancel
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let tipo = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        return tipo.hasPrefix("attachment") || !response.canShowMIMEType ? .download : .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fallo(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { cargar() }
}

extension PanelViewController: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(action.request) // enlaces del propio panel que piden otra pestaña
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await preguntar(message, cancelable: false)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await preguntar(message, cancelable: true)
    }
}

extension PanelViewController: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let carpeta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let destino = carpeta.appendingPathComponent(suggestedFilename)
        descargas[ObjectIdentifier(download)] = destino
        return destino
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let archivo = descargas.removeValue(forKey: ObjectIdentifier(download)) else { return }
        present(UIActivityViewController(activityItems: [archivo], applicationActivities: nil), animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        descargas.removeValue(forKey: ObjectIdentifier(download))
    }
}
