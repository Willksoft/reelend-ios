import CryptoKit
import Security
import UIKit
import WebKit

/// Lo que la tarjeta de Binance del panel (server/gateway/static/binance.js) puede pedir: «leer», «conectar» y «quitar».
/// Las claves se escriben en una ventana de la propia app, fuera de la página, y nunca se le entregan.
final class PuenteBinance: NSObject, WKScriptMessageHandlerWithReply {
    private weak var pantalla: UIViewController?
    private let binance = Binance { clave, texto in
        HMAC<SHA256>.authenticationCode(for: Data(texto.utf8), using: SymmetricKey(data: Data(clave.utf8))).map { String(format: "%02x", $0) }.joined()
    }

    init(_ pantalla: UIViewController) {
        self.pantalla = pantalla
        super.init()
        // Ejemplo oficial de Binance: si la firma estuviera mal, la compilación de prueba no abre.
        assert(binance.firma("NhqPtmdSJYdKjVHjA7PZj4Mge3R5YNiP1e3UZjInClVN65XAbvqqM6A7H5fATj0j",
                             "symbol=LTCBTC&side=BUY&type=LIMIT&timeInForce=GTC&quantity=1&price=0.1&recvWindow=5000&timestamp=1499827319559")
               == "c8db56825ae71d6d79447849e617115f4a920fa2acdcab2b053c4b2838bd6b71")
    }

    @MainActor
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        let origen = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, origen.protocol == "https", origen.host == inicio.host else { return (nil, "no permitido") }
        switch message.body as? String {
        case "leer": return (await leer(), nil)
        case "quitar":
            Llavero.borra()
            return (["conectado": false], nil)
        case "conectar":
            guard let (api, secreta) = await pregunta() else { return (await leer(), nil) }
            do { try Llavero.guarda(try await binance.revisa(api: api, secreta: secreta)) }
            catch { return (["conectado": false, "aviso": (error as? Binance.Fallo)?.texto ?? "No se pudo guardar la clave en el iPhone."], nil) }
            return (await leer(), nil)
        default: return (nil, "no permitido")
        }
    }

    private func leer() async -> [String: Any] {
        guard let claves = Llavero.lee() else { return ["conectado": false] }
        do { return ["conectado": true, "cuenta": try await binance.saldo(claves)] }
        catch { return ["conectado": true, "error": (error as? Binance.Fallo)?.texto ?? Binance.raro.texto] }
    }

    @MainActor
    private func pregunta() async -> (String, String)? {
        guard let pantalla, pantalla.presentedViewController == nil else { return nil }
        return await withCheckedContinuation { respuesta in
            let alerta = UIAlertController(title: "Conectar Binance", message: "Usa una clave solo de lectura. Se guarda en este iPhone y no pasa por el servidor de Reelend.", preferredStyle: .alert)
            for nombre in ["API Key", "Secret Key"] {
                alerta.addTextField {
                    $0.placeholder = nombre
                    $0.isSecureTextEntry = true
                    $0.textContentType = .oneTimeCode // que no ofrezca guardarla como contraseña
                    $0.autocorrectionType = .no
                    $0.clearButtonMode = .whileEditing
                }
            }
            alerta.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in respuesta.resume(returning: nil) })
            let conectar = UIAlertAction(title: "Conectar", style: .default) { [unowned alerta] _ in
                respuesta.resume(returning: (alerta.textFields?[0].text ?? "", alerta.textFields?[1].text ?? ""))
            }
            alerta.addAction(conectar)
            alerta.preferredAction = conectar
            pantalla.present(alerta, animated: true)
        }
    }
}

/// Las dos claves, cifradas por iOS: solo con el teléfono desbloqueado, sin copia en iCloud ni en otro dispositivo.
private enum Llavero {
    private static let base: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.willksoft.reelend.binance", kSecAttrAccount: "lectura"]

    static func lee() -> Binance.Claves? {
        var dato: CFTypeRef?
        guard SecItemCopyMatching(base.merging([kSecReturnData: true]) { $1 } as CFDictionary, &dato) == errSecSuccess, let dato = dato as? Data else { return nil }
        return try? JSONDecoder().decode(Binance.Claves.self, from: dato)
    }
    static func guarda(_ claves: Binance.Claves) throws {
        borra()
        let nuevo = base.merging([kSecValueData: try JSONEncoder().encode(claves), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 }
        let estado = SecItemAdd(nuevo as CFDictionary, nil)
        if estado != errSecSuccess { throw Binance.Fallo(texto: "No se pudo guardar la clave en el iPhone (error \(estado)).") }
    }
    static func borra() { SecItemDelete(base as CFDictionary) }
}
