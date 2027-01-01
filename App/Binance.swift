import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // solo para las pruebas en Linux
#endif

/// Lee el saldo de Binance.com desde el iPhone. Solo consulta: aquí no hay código que compre, venda ni retire.
/// Las claves se quedan en el llavero de este teléfono; al panel solo llega el saldo ya sumado.
struct Binance {
    struct Claves: Codable, Equatable { let api: String, secreta: String }
    struct Fallo: Error { let texto: String }

    var base = URL(string: "https://api.binance.com")!
    /// HMAC-SHA256 en hexadecimal: (clave, texto).
    let firma: (String, String) -> String

    /// Permisos que una clave de solo lectura no tiene.
    static let peligrosos = ["enableWithdrawals", "enableInternalTransfer", "permitsUniversalTransfer", "enableSpotAndMarginTrading",
                             "enableMargin", "enableFutures", "enableVanillaOptions", "enablePortfolioMarginTrading", "enableFixApiTrade"]

    /// Comprueba lo pegado y que la clave solo pueda leer. Si no, explica por qué.
    func revisa(api: String, secreta: String) async throws -> Claves {
        let limpia = { (t: String) in t.filter { !$0.isWhitespace } }
        let claves = Claves(api: limpia(api), secreta: limpia(secreta))
        if claves.api.isEmpty || claves.secreta.isEmpty { throw Fallo(texto: "Pega las dos claves: la API Key y la Secret Key.") }
        if claves.api == claves.secreta { throw Fallo(texto: "Pegaste la misma clave dos veces. La API Key y la Secret Key son distintas.") }
        for (nombre, clave) in [("API Key", claves.api), ("Secret Key", claves.secreta)] {
            guard clave.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { throw Fallo(texto: "La \(nombre) tiene símbolos que no van. Usa una clave generada por el sistema.") }
            if clave.count != 64 { throw Fallo(texto: "La \(nombre) tiene \(clave.count) caracteres y debe tener 64. Cópiala completa.") }
        }
        let permisos = try await pide("/sapi/v1/account/apiRestrictions", claves: claves) as? [String: Any] ?? [:]
        guard permisos["enableReading"] as? Bool == true else { throw Fallo(texto: "Esa clave no tiene permiso de lectura. Actívalo en Binance.") }
        if Self.peligrosos.contains(where: { permisos[$0] as? Bool == true }) {
            throw Fallo(texto: "Esa clave puede operar o mover dinero, así que no la guardo. Deja activado solo el permiso de lectura.")
        }
        return claves
    }

    /// {total, monedas: [{moneda, cantidad, valor}]} en dólares. «valor» es null si Binance no da su precio.
    func saldo(_ claves: Claves) async throws -> [String: Any] {
        let cuenta = try await pide("/api/v3/account", "omitZeroBalances=true&", claves: claves)
        let carteras = try? await pide("/sapi/v1/asset/wallet/balance", "quoteAsset=USDT&", claves: claves)
        let lista = try await pide("/api/v3/ticker/price")
        guard let saldos = (cuenta as? [String: Any])?["balances"] as? [[String: Any]],
              let precios = lista as? [[String: Any]] else { throw Self.raro }
        var precio: [String: Double] = [:]
        for p in precios { if let s = p["symbol"] as? String, let v = Self.numero(p["price"]) { precio[s] = v } }
        // El total de Binance cuenta todas las carteras (spot, fondos, Earn…). Si esa consulta falla, queda el de spot.
        let todas = (carteras as? [[String: Any]])?.reduce(0) { $0 + (Self.numero($1["balance"]) ?? 0) }
        return Self.resume(saldos, precio, todas: todas)
    }

    static func resume(_ saldos: [[String: Any]], _ precio: [String: Double], todas: Double?) -> [String: Any] {
        func vale(_ moneda: String) -> Double? {
            if ["USDT", "USDC", "FDUSD", "USD"].contains(moneda) { return 1 }
            for q in ["USDT", "USDC", "FDUSD"] { if let v = precio[moneda + q], v > 0 { return v } }
            if let v = precio[moneda + "BTC"], v > 0, let btc = precio["BTCUSDT"] { return v * btc }
            return moneda.hasPrefix("LD") && moneda.count > 3 ? vale(String(moneda.dropFirst(2))) : nil // LDBTC: bitcoin en Earn
        }
        var total = 0.0
        var monedas: [(nombre: String, cantidad: Double, valor: Double?)] = []
        for s in saldos {
            guard let nombre = s["asset"] as? String else { continue }
            let cantidad = (numero(s["free"]) ?? 0) + (numero(s["locked"]) ?? 0)
            guard cantidad > 0 else { continue }
            let valor = vale(nombre).map { $0 * cantidad }
            total += valor ?? 0
            monedas.append((nombre, cantidad, valor))
        }
        monedas.sort { ($0.valor ?? -1, $1.nombre) > ($1.valor ?? -1, $0.nombre) }
        return ["total": max(total, todas ?? 0), "monedas": monedas.map { ["moneda": $0.nombre, "cantidad": $0.cantidad, "valor": $0.valor as Any? ?? NSNull()] as [String: Any] }]
    }

    static let raro = Fallo(texto: "Binance contestó algo que no se entiende. Inténtalo en unos minutos.")
    static func numero(_ v: Any?) -> Double? { (v as? String).flatMap(Double.init) ?? v as? Double }

    /// Una consulta GET. Con claves va firmada y con la hora de Binance: la del teléfono puede ir mal.
    private func pide(_ ruta: String, _ datos: String = "", claves: Claves? = nil) async throws -> Any {
        var consulta = datos
        if let claves {
            guard let hora = ((try await pide("/api/v3/time")) as? [String: Any])?["serverTime"] as? NSNumber else { throw Self.raro }
            consulta += "recvWindow=10000&timestamp=\(hora.int64Value)"
            consulta += "&signature=" + firma(claves.secreta, consulta)
        }
        var pedido = URLRequest(url: URL(string: base.absoluteString + ruta + (consulta.isEmpty ? "" : "?" + consulta))!, timeoutInterval: 15)
        pedido.cachePolicy = .reloadIgnoringLocalCacheData
        if let claves { pedido.setValue(claves.api, forHTTPHeaderField: "X-MBX-APIKEY") }
        let cuerpo: Data, estado: Int
        do {
            let (d, r) = try await Self.sesion.data(for: pedido)
            (cuerpo, estado) = (d, (r as? HTTPURLResponse)?.statusCode ?? 0)
        } catch { throw Fallo(texto: "No se pudo hablar con Binance. Revisa tu conexión a internet.") }
        let json = try? JSONSerialization.jsonObject(with: cuerpo)
        guard estado == 200 else { throw Fallo(texto: Self.explica(estado, ((json as? [String: Any])?["code"] as? NSNumber)?.intValue ?? 0)) }
        guard let json else { throw Self.raro }
        return json
    }

    /// Sin caché ni cookies: el saldo no queda escrito en el teléfono.
    private static let sesion = URLSession(configuration: .ephemeral)

    static func explica(_ estado: Int, _ codigo: Int) -> String {
        let cod = " (error \(codigo == 0 ? estado : codigo))."
        switch (estado, codigo) {
        case (_, -1022): return "La Secret Key no corresponde a esa API Key\(cod) Copia las dos otra vez."
        case (_, -2014), (_, -2015), (401, _): return "Binance no acepta la API Key\(cod) Revisa que siga activa, que pueda leer y que no limite las IP."
        case (_, -1021): return "La hora no coincide con la de Binance\(cod) Inténtalo otra vez."
        case (451, _), (403, _): return "Binance no acepta conexiones desde donde estás ahora\(cod)"
        case (429, _), (418, _): return "Binance recibió demasiadas consultas\(cod) Espera unos minutos."
        default: return "Binance tiene una falla de su lado\(cod) Inténtalo en unos minutos."
        }
    }
}
