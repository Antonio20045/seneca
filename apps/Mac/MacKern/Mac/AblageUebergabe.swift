import Foundation

struct AblageUebergabe: AblageWeg {
    static let unterordner = "_eingang/chat"
    static let ohneSpiegel: Set<String> = ["mp4", "mov", "wav", "m4a"]
    static let warteSekunden = 60

    var wurzel = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Ablage", isDirectory: true)
    var konfigurationen = [".config/syncthing", "Library/Application Support/Syncthing", ".local/state/syncthing"]
    var adresse = "http://127.0.0.1:8384"
    var ordnerId = "ablage"
    var hoechstGroesse: Int { 200_000_000 }

    func problem(endung: String, groesse: Int) -> String? {
        if Self.ohneSpiegel.contains(endung.lowercased()) { return "Filme und Ton kann ich dem Mitarbeiter noch nicht schicken." }
        return groesse > hoechstGroesse ? ChatAnhang.zuGross : nil
    }

    static func sauber(_ name: String) -> String {
        let ersatz: [Character: String] = ["ä": "ae", "ö": "oe", "ü": "ue", "Ä": "Ae", "Ö": "Oe", "Ü": "Ue", "ß": "ss", " ": "_"]
        let t = name.map { ersatz[$0] ?? ($0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) ? String($0) : "_") }.joined()
        return t.hasPrefix(".") ? "_" + t : t
    }

    func uebergib(_ datei: URL, name: String) async throws -> String {
        let ziel = wurzel.appendingPathComponent(Self.unterordner, isDirectory: true)
        guard FileManager.default.fileExists(atPath: wurzel.path) else { throw SenecaError.message("Die Ablage (~/Ablage) gibt es auf diesem Mac nicht. Die Nachricht ist nicht gesendet.") }
        let key = try Self.schluessel(konfigurationen: konfigurationen)
        let tag = Self.datum.string(from: Date())
        let dateiname = try await Task.detached(priority: .userInitiated) { () -> String in
            let fm = FileManager.default
            try fm.createDirectory(at: ziel, withIntermediateDirectories: true)
            let basis = tag + "-" + Self.sauber(name), endung = (basis as NSString).pathExtension, stamm = (basis as NSString).deletingPathExtension
            var ablegeName = basis, n = 1
            while fm.fileExists(atPath: ziel.appendingPathComponent(ablegeName).path) {
                n += 1
                ablegeName = stamm + "-\(n)" + (endung.isEmpty ? "" : "." + endung)
            }
            let zwischen = ziel.appendingPathComponent(".syncthing.\(ablegeName).tmp")
            try? fm.removeItem(at: zwischen)
            try fm.copyItem(at: datei, to: zwischen)
            try fm.moveItem(at: zwischen, to: ziel.appendingPathComponent(ablegeName))
            return ablegeName
        }.value
        let pfad = Self.unterordner + "/" + dateiname
        let groesse = ((try? FileManager.default.attributesOfItem(atPath: datei.path))?[.size] as? NSNumber)?.intValue ?? 0
        try await warteAufServer(pfad: pfad, groesse: groesse, key: key)
        return pfad
    }

    static let datum: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    static func schluessel(konfigurationen: [String]) throws -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        for k in konfigurationen {
            guard let xml = try? String(contentsOf: home.appendingPathComponent(k + "/config.xml"), encoding: .utf8),
                  let a = xml.range(of: "<apikey>"), let b = xml.range(of: "</apikey>", range: a.upperBound..<xml.endIndex) else { continue }
            let key = String(xml[a.upperBound..<b.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty { return key }
        }
        throw SenecaError.message("Syncthing ist auf diesem Mac nicht eingerichtet. Die Nachricht ist nicht gesendet.")
    }

    private func anfrage(_ pfad: String, key: String, post: Bool = false) async throws -> [String: Any] {
        guard let url = URL(string: adresse + pfad) else { throw SenecaError.offline }
        var r = URLRequest(url: url, timeoutInterval: 8)
        r.setValue(key, forHTTPHeaderField: "X-API-Key")
        if post { r.httpMethod = "POST" }
        let (daten, antwort) = try await URLSession.shared.data(for: r)
        guard (antwort as? HTTPURLResponse)?.statusCode == 200 else { throw SenecaError.offline }
        return (try? JSONSerialization.jsonObject(with: daten) as? [String: Any]) ?? [:]
    }

    private func anderesGeraet(key: String) async throws -> String {
        let ich = try await anfrage("/rest/system/status", key: key)["myID"] as? String
        let ordner = try await anfrage("/rest/config/folders/" + ordnerId, key: key)
        let ids = (ordner["devices"] as? [[String: Any]])?.compactMap { $0["deviceID"] as? String }.filter { $0 != ich } ?? []
        guard let id = ids.first else { throw SenecaError.message("Syncthing kennt kein Server-Gerät für die Ablage. Die Nachricht ist nicht gesendet.") }
        return id
    }

    func warteAufServer(pfad: String, groesse: Int, key: String) async throws {
        let nicht = SenecaError.message("Die Datei ist nicht innerhalb von \(Self.warteSekunden) Sekunden beim Mitarbeiter angekommen. Die Nachricht ist nicht gesendet. Bitte versuch es gleich noch einmal.")
        let server: String
        do {
            server = try await anderesGeraet(key: key)
            let sub = pfad.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? pfad
            _ = try await anfrage("/rest/db/scan?folder=\(ordnerId)&sub=\(sub)", key: key, post: true)
        } catch let e as SenecaError {
            if case .offline = e { throw SenecaError.message("Syncthing antwortet nicht. Die Nachricht ist nicht gesendet.") }
            throw e
        }
        let abfrage = "/rest/db/file?folder=\(ordnerId)&file=" + (pfad.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? pfad)
        let ende = Date().addingTimeInterval(Double(Self.warteSekunden))
        while Date() < ende {
            if let a = try? await anfrage(abfrage, key: key),
               (a["availability"] as? [[String: Any]])?.contains(where: { $0["id"] as? String == server }) == true,
               ((a["global"] as? [String: Any])?["size"] as? NSNumber)?.intValue == groesse { return }
            try await Task.sleep(for: .seconds(1))
        }
        throw nicht
    }
}
