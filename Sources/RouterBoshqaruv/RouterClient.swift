import Foundation

enum RouterError: LocalizedError {
    case loginFailed(String)
    case sessionExpired
    case noToken
    case http(Int)
    case notConnected

    var errorDescription: String? {
        switch self {
        case .loginFailed(let m): return m
        case .sessionExpired: return tr("Sessiya tugadi, qayta ulanmoqda.", "Session expired, reconnecting.")
        case .noToken: return tr("Router tokenini olib bo'lmadi.", "Could not get the router token.")
        case .http(let c): return tr("Router xatosi (HTTP \(c)).", "Router error (HTTP \(c)).")
        case .notConnected: return tr("Routerga ulanib bo'lmadi. Uy Wi-Fi'iga ulanganmisiz?", "Can't reach the router. Are you on your home Wi-Fi?")
        }
    }
}

/// Huawei EG8145V5 veb-paneli bilan ishlaydigan klient.
actor RouterClient {
    let host: String
    private var cookie = "body:Language:english:id=-1"
    private var credentials: (String, String)?
    private let session: URLSession

    init(host: String = "192.168.100.1") {
        self.host = host
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForRequest = 10
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
    }

    // MARK: - HTTP

    private func request(_ path: String, form: [(String, String)]? = nil, post: Bool = false) async throws -> String {
        guard let url = URL(string: "http://\(host)/" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) else {
            throw RouterError.notConnected
        }
        var req = URLRequest(url: url)
        req.httpMethod = (form != nil || post) ? "POST" : "GET"
        req.setValue("Cookie=\(cookie)", forHTTPHeaderField: "Cookie")
        req.setValue("http://\(host)/index.asp", forHTTPHeaderField: "Referer")
        if let form {
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Self.encode(form).data(using: .utf8)
        }
        let data: Data, resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw RouterError.notConnected
        }
        if let http = resp as? HTTPURLResponse {
            if let sc = http.value(forHTTPHeaderField: "Set-Cookie"),
               let r = sc.range(of: "Cookie=") {
                let rest = sc[r.upperBound...]
                cookie = String(rest.prefix { $0 != ";" })
            }
            if http.statusCode >= 400 { throw RouterError.http(http.statusCode) }
        }
        var text = String(decoding: data, as: UTF8.self)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        return text
    }

    static func encode(_ form: [(String, String)]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return form.map { k, v in
            let ek = k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k
            let ev = (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
    }

    private func isLoginPage(_ text: String) -> Bool {
        text.contains("txt_Password") && text.contains("LoginSubmit")
    }

    /// Sessiya tugagan bo'lsa avtomatik qayta login qiladi.
    private func page(_ path: String, post: Bool = false) async throws -> String {
        do {
            let text = try await request(path, post: post)
            if !needsLogin(text, post: post) { return text }
        } catch RouterError.http(let code) where code == 401 || code == 403 {
            // Sessiya boshqa joydan yopilgan — qayta kiramiz.
        }
        try await relogin()
        return try await request(path, post: post)
    }

    private func needsLogin(_ text: String, post: Bool) -> Bool {
        isLoginPage(text) || (post && text.contains("window.location") && text.contains("login.asp"))
    }

    // MARK: - Sessiya

    func login(user: String, password: String) async throws {
        let tok = try await request("asp/GetRandCount.asp", post: true).trimmingCharacters(in: .whitespacesAndNewlines)
        cookie = "body:Language:english:id=-1"
        _ = try await request("login.cgi", form: [
            ("UserName", user),
            ("PassWord", Data(password.utf8).base64EncodedString()),
            ("Language", "english"),
            ("x.X_HW_Token", tok),
        ])
        guard cookie.contains("sid=") else {
            throw RouterError.loginFailed(tr("Login rad etildi: parol xato yoki boshqa joyda admin sessiya ochiq.", "Login rejected: wrong password, or another admin session is open."))
        }
        let idx = try await request("index.asp")
        if isLoginPage(idx) { throw RouterError.loginFailed(tr("Login qabul qilinmadi.", "Login was not accepted.")) }
        credentials = (user, password)
    }

    private var reloginTask: Task<Void, Error>?

    /// Bir vaqtda kelgan so'rovlar uchun bitta qayta login.
    private func relogin() async throws {
        if let t = reloginTask { return try await t.value }
        guard let (u, p) = credentials else { throw RouterError.sessionExpired }
        let t = Task { try await self.login(user: u, password: p) }
        reloginTask = t
        defer { reloginTask = nil }
        try await t.value
    }

    func logout() async {
        guard let tok = try? await token(from: "CustomApp/mainpage.asp") else { return }
        _ = try? await request("logout.cgi?RequestFile=html/logout.html", form: [("x.X_HW_Token", tok)])
        credentials = nil
    }

    private func token(from path: String) async throws -> String {
        let html = try await page(path)
        guard let t = JSParser.token(in: html) else { throw RouterError.noToken }
        return t
    }

    /// O'zgartiruvchi so'rov (set.cgi / add.cgi / del.cgi).
    private func submit(_ action: String, params: [(String, String)], tokenPage: String) async throws {
        for attempt in 0..<2 {
            let tok = try await token(from: tokenPage)
            do {
                let resp = try await request(action, form: params + [("x.X_HW_Token", tok)])
                if !isLoginPage(resp) { return }
            } catch RouterError.http(let code) where (code == 401 || code == 403) && attempt == 0 {
            }
            if attempt == 0 { try await relogin() }
        }
        throw RouterError.sessionExpired
    }

    // MARK: - O'qish

    func devices() async throws -> [ConnectedDevice] {
        let t = try await page("html/bbsp/common/GetLanUserDevInfo.asp", post: true)
        // Router sahifasi ro'yxatni ikki marta yozadi — domen bo'yicha takrorlarni tashlaymiz.
        var seen = Set<String>()
        return JSParser.calls("USERDevice", in: t).compactMap { a in
            guard a[safe: 0].hasPrefix("InternetGatewayDevice"), seen.insert(a[safe: 0]).inserted else { return nil }
            return ConnectedDevice(domain: a[safe: 0], ip: a[safe: 1], mac: a[safe: 2].lowercased(),
                                   port: a[safe: 3], portType: a[safe: 7],
                                   online: a[safe: 6].lowercased() == "online",
                                   connectedTime: a[safe: 8], hostName: a[safe: 9], alias: a[safe: 13],
                                   leaseRemaining: Int(a[safe: 15]) ?? 0, userType: a[safe: 14].isEmpty ? "0" : a[safe: 14])
        }
    }

    func radios() async throws -> [RadioSettings] {
        let t = try await page("html/amp/wlanbasic/WlanBasic.asp?2G")
        var seen = Set<String>()
        return JSParser.calls("stWlanWifi", in: t).compactMap { a in
            let dom = a[safe: 0]
            guard dom.contains("WLANConfiguration"), seen.insert(dom).inserted else { return nil }
            let auto = a[safe: 8] == "1"
            return RadioSettings(domain: dom, mode: a[safe: 4], channel: auto ? 0 : (Int(a[safe: 5]) ?? 0),
                                 power: Int(a[safe: 6]) ?? 100, width: Int(a[safe: 9]) ?? 1)
        }.sorted { !$0.is5G && $1.is5G }
    }

    /// Kanal, kanal kengligi, signal kuchi va standartni saqlaydi (router saytidagi Advanced sahifasi kabi).
    func saveRadio(_ r: RadioSettings) async throws {
        let page = "html/amp/wlanadv/WlanAdvance.asp?" + (r.is5G ? "5G" : "2G")
        try await submit("set.cgi?y=\(r.domain)&RequestFile=html/amp/wlanadv/WlanAdvance.asp", params: [
            ("y.Channel", String(r.channel)),
            ("y.AutoChannelEnable", r.channel == 0 ? "1" : "0"),
            ("y.X_HW_HT20", String(r.width)),
            ("y.TransmitPower", String(r.power)),
            ("y.X_HW_Standard", r.mode),
        ], tokenPage: page)
    }

    func wlans() async throws -> [WlanNetwork] {
        let t = try await page("html/amp/wlanbasic/WlanBasic.asp?2G")
        var keys: [String: String] = [:]
        for a in JSParser.calls("stPreSharedKey", in: t) {
            let dom = a[safe: 0].replacingOccurrences(of: ".PreSharedKey.1", with: "")
            keys[dom] = a[safe: 1]
        }
        var standards: [String: String] = [:]
        for a in JSParser.calls("stWlanWifi", in: t) where !a[safe: 0].isEmpty {
            standards[a[safe: 0]] = a[safe: 4]
        }
        return JSParser.calls("stWlan", in: t).compactMap { a in
            let dom = a[safe: 0]
            guard dom.contains("WLANConfiguration") else { return nil }
            let beacon = a[safe: 7]
            let enc: String
            switch beacon {
            case "WPA": enc = a[safe: 12]
            case "11i", "WPA2": enc = a[safe: 14]
            default: enc = a[safe: 16]
            }
            let radio = a[safe: 23]
            return WlanNetwork(domain: dom, ifName: a[safe: 1], enabled: a[safe: 2] == "1", ssid: a[safe: 3],
                               advertised: a[safe: 4] == "1", maxClients: Int(a[safe: 5]) ?? 32,
                               wmm: a[safe: 6] == "1", beaconType: beacon,
                               encryption: enc.isEmpty ? "AESEncryption" : enc,
                               password: keys[dom] ?? "", radio: radio,
                               standard: standards[dom] ?? (radio.hasSuffix(".2") ? "11ac" : "11bgn"))
        }
    }

    func optic() async throws -> OpticInfo {
        let t = try await page("html/amp/opticinfo/opticinfo.asp")
        guard let a = JSParser.calls("stOpticInfo", in: t).first else { return OpticInfo() }
        return OpticInfo(linkStatus: a[safe: 1], txPower: a[safe: 2].trimmingCharacters(in: .whitespaces),
                         rxPower: a[safe: 3].trimmingCharacters(in: .whitespaces), voltage: a[safe: 4],
                         temperature: a[safe: 5], bias: a[safe: 6])
    }

    func wan() async throws -> WanInfo {
        let t = try await page("html/bbsp/common/getwanlist.asp", post: true)
        let all = JSParser.calls("WanPPP", in: t).filter { $0[safe: 0].contains("WANPPPConnection") || $0[safe: 0].contains("WANIPConnection") }
        let a = all.first { $0[safe: 7].uppercased().contains("INTERNET") } ?? all.first ?? []
        return WanInfo(name: a[safe: 7], status: a[safe: 11].isEmpty ? a[safe: 4] : a[safe: 11],
                       ip: a[safe: 13], gateway: a[safe: 14], uptimeSeconds: Int(a[safe: 39]) ?? 0)
    }

    func deviceInfo() async throws -> DeviceInfo {
        let t = try await page("html/ssmp/deviceinfo/deviceinfo.asp")
        guard let a = JSParser.calls("stDeviceInfo", in: t).first else { return DeviceInfo() }
        return DeviceInfo(model: a[safe: 4], serial: a[safe: 1], hardware: a[safe: 2], software: a[safe: 3],
                          description: a[safe: 8])
    }

    func wifiFilter() async throws -> (enabled: Bool, policy: String, entries: [MacFilterEntry]) {
        let pageText = try await page("html/bbsp/wlanmacfilter/wlanmacfilter.asp")
        let list = try await page("html/bbsp/userdevinfo/getwlanmacfilterinfo.asp", post: true)
        let entries = JSParser.calls("stWlanMacFilter", in: list).filter { $0[safe: 0].hasPrefix("Internet") }
            .map { MacFilterEntry(domain: $0[safe: 0], mac: $0[safe: 2].lowercased(), ssid: $0[safe: 1]) }
        return (JSParser.variable("enableFilter", in: pageText) == "1",
                JSParser.variable("Mode", in: pageText) ?? "0", entries)
    }

    func lanFilter() async throws -> (enabled: Bool, policy: String, entries: [MacFilterEntry]) {
        let pageText = try await page("html/bbsp/macfilter/macfilter.asp")
        let list = try await page("html/bbsp/userdevinfo/getmacfilterinfo.asp", post: true)
        let entries = JSParser.calls("stMacFilter", in: list).filter { $0[safe: 0].hasPrefix("Internet") }
            .map { MacFilterEntry(domain: $0[safe: 0], mac: $0[safe: 1].lowercased(), ssid: nil) }
        return (JSParser.variable("enableFilter", in: pageText) == "1",
                JSParser.variable("Mode", in: pageText) ?? "0", entries)
    }

    // MARK: - O'zgartirish

    private let wlanPage = "html/amp/wlanbasic/WlanBasic.asp?2G"

    /// SSID nomi, paroli (WPA2-PSK AES), ko'rinishi, yoqilganligi va ulanishlar limitini saqlaydi.
    func saveWlan(_ w: WlanNetwork) async throws {
        let d = w.domain
        let action = "set.cgi?w=InternetGatewayDevice.X_HW_DEBUG.AMP.WifiCoverSetWlanBasic&y=\(d)&k=\(d).PreSharedKey.1&RequestFile=html/amp/wlanbasic/WlanBasic.asp"
        let en = w.enabled ? "1" : "0", adv = w.advertised ? "1" : "0", wmm = w.wmm ? "1" : "0"
        let params: [(String, String)] = [
            ("y.Enable", en),
            ("y.SSIDAdvertisementEnabled", adv),
            ("y.SSID", w.ssid),
            ("y.X_HW_AssociateNum", String(w.maxClients)),
            ("y.BeaconType", "11i"),
            ("y.IEEE11iAuthenticationMode", "PSKAuthentication"),
            ("y.IEEE11iEncryptionModes", "AESEncryption"),
            ("k.PreSharedKey", w.password),
            ("w.SsidInst", String(w.instance)),
            ("w.SSID", w.ssid),
            ("w.Enable", en),
            ("w.Standard", w.standard),
            ("w.BasicAuthenticationMode", "None"),
            ("w.BasicEncryptionModes", "AESEncryption"),
            ("w.WPAAuthenticationMode", "EAPAuthentication"),
            ("w.WPAEncryptionModes", "AESEncryption"),
            ("w.IEEE11iAuthenticationMode", "PSKAuthentication"),
            ("w.IEEE11iEncryptionModes", "AESEncryption"),
            ("w.MixAuthenticationMode", "EAPAuthentication"),
            ("w.MixEncryptionModes", "AESEncryption"),
            ("w.SSIDAdvertisementEnabled", adv),
            ("w.WMMEnable", wmm),
            ("w.MaxAssociateNum", String(w.maxClients)),
            ("w.BeaconType", "11i"),
            ("w.WEPEncryptionLevel", "104-bit"),
            ("w.WEPKeyIndex", "1"),
            ("w.Key", w.password),
        ]
        try await submit(action, params: params, tokenPage: wlanPage)
    }

    /// Yangi (mehmon) SSID yaratadi: avval o'chiq holda qo'shiladi, keyin parol bilan yoqiladi.
    func createGuest(ssid: String, password: String, maxClients: Int, band5G: Bool) async throws {
        let before = Set(try await wlans().map(\.domain))
        let radio = band5G ? "InternetGatewayDevice.LANDevice.1.WiFi.Radio.2" : "InternetGatewayDevice.LANDevice.1.WiFi.Radio.1"
        try await submit("add.cgi?y=InternetGatewayDevice.LANDevice.1.WLANConfiguration&RequestFile=html/amp/wlanbasic/WlanBasic.asp",
                         params: [("y.Enable", "0"), ("y.SSIDAdvertisementEnabled", "1"), ("y.WMMEnable", "1"),
                                  ("y.SSID", ssid), ("y.X_HW_AssociateNum", String(maxClients)), ("y.LowerLayers", radio)],
                         tokenPage: wlanPage)
        guard var created = try await wlans().first(where: { !before.contains($0.domain) }) else {
            throw RouterError.loginFailed(tr("Router yangi SSID yaratmadi (SSID'lar soni limitga yetgan bo'lishi mumkin).", "The router did not create the new SSID (the SSID limit may be reached)."))
        }
        created.ssid = ssid
        created.password = password
        created.maxClients = maxClients
        created.enabled = true
        created.advertised = true
        try await saveWlan(created)
    }

    func deleteWlan(_ w: WlanNetwork) async throws {
        guard !w.isPrimary else { return }
        try await submit("set.cgi?y=InternetGatewayDevice.X_HW_DEBUG.AMP.ParallelDelSsid&RequestFile=html/amp/wlanbasic/WlanBasic.asp",
                         params: [("y.DeleteInstArray", String(w.instance))], tokenPage: wlanPage)
        try await submit("del.cgi?RequestFile=html/amp/wlanbasic/WlanBasic.asp", params: [(w.domain, "")], tokenPage: wlanPage)
    }

    /// Qurilmani internetdan uzadi (qora ro'yxat). Wi-Fi qurilmalar Wi-Fi filtriga, simlilar LAN filtriga qo'shiladi.
    /// Qurilmaga routerning o'zida nom (alias) beradi. Bo'sh nom — aliasni o'chiradi.
    func setAlias(_ dev: ConnectedDevice, to alias: String) async throws {
        // Router ro'yxat raqamlarini o'zgartirishi mumkin — domenni MAC bo'yicha yangidan topamiz.
        guard let cur = try await devices().first(where: { $0.mac == dev.mac }) else {
            throw RouterError.loginFailed(tr("Router bu qurilmani endi ro'yxatda ko'rsatmayapti.", "The router no longer lists this device."))
        }
        let p = "html/bbsp/userdevinfo/userdetdevinfo.asp"
        try await submit("set.cgi?x=\(cur.domain)&RequestFile=\(p)", params: [
            ("x.UserDevAlias", String(alias.prefix(31))),
            ("x.UserSpecifiedDeviceType", cur.userType),
        ], tokenPage: p)
    }

    func block(_ dev: ConnectedDevice) async throws {
        if Self.localIPv4s().contains(dev.ip) {
            throw RouterError.loginFailed(tr("Bu qurilma — siz ishlatayotgan Mac. Uni bloklasangiz, router bilan aloqa uziladi.", "This device is the Mac you are using. Blocking it would cut you off from the router."))
        }
        if dev.isWifi {
            // Router blokni har bir SSID uchun alohida saqlaydi — qurilma boshqa diapazonga
            // (2.4 ↔ 5 GHz) yoki mehmon tarmog'iga o'tib olmasligi uchun hammasiga yozamiz.
            let p = "html/bbsp/wlanmacfilter/wlanmacfilter.asp"
            var insts = Set(try await wlans().map(\.instance))
            if let i = dev.ssidInstance { insts.insert(i) }
            let existing = Set(try await wifiFilter().entries.filter { $0.mac == dev.mac }.compactMap(\.ssid))
            for inst in insts.sorted() where !existing.contains("SSID-\(inst)") {
                try await submit("add.cgi?x=InternetGatewayDevice.X_HW_Security.WLANMacFilter&RequestFile=\(p)",
                                 params: [("x.SourceMACAddress", dev.mac), ("x.SSIDName", "SSID-\(inst)"),
                                          ("x.DeviceName", String(dev.name.prefix(31))), ("x.Enable", "1")], tokenPage: p)
            }
            // Qora ro'yxat rejimi (0) — oq ro'yxat hech qachon yoqilmaydi.
            try await submit("set.cgi?x=InternetGatewayDevice.X_HW_Security&RequestFile=\(p)",
                             params: [("x.WlanMacFilterPolicy", "0"), ("x.WlanMacFilterRight", "1")], tokenPage: p)
        } else {
            let p = "html/bbsp/macfilter/macfilter.asp"
            try await submit("add.cgi?x=InternetGatewayDevice.X_HW_Security.MacFilter&RequestFile=\(p)",
                             params: [("x.SourceMACAddress", dev.mac), ("x.DeviceAlias", String(dev.name.prefix(31)))], tokenPage: p)
            try await submit("set.cgi?x=InternetGatewayDevice.X_HW_Security&RequestFile=\(p)",
                             params: [("x.MacFilterPolicy", "0"), ("x.MacFilterRight", "1")], tokenPage: p)
        }
    }

    /// Filtrni yoqish/o'chirish (har doim qora ro'yxat rejimida).
    func setFilterEnabled(wifi: Bool, enabled: Bool, tokenPage: String) async throws {
        let params: [(String, String)] = wifi
            ? [("x.WlanMacFilterPolicy", "0"), ("x.WlanMacFilterRight", enabled ? "1" : "0")]
            : [("x.MacFilterPolicy", "0"), ("x.MacFilterRight", enabled ? "1" : "0")]
        try await submit("set.cgi?x=InternetGatewayDevice.X_HW_Security&RequestFile=\(tokenPage)", params: params, tokenPage: tokenPage)
    }

    /// Qurilmaning shu filtrdagi barcha yozuvlarini (hamma SSID'lar) o'chiradi.
    func unblock(_ entry: MacFilterEntry) async throws {
        let wifi = entry.ssid != nil
        let p = wifi ? "html/bbsp/wlanmacfilter/wlanmacfilter.asp" : "html/bbsp/macfilter/macfilter.asp"
        let all = wifi ? try await wifiFilter().entries : try await lanFilter().entries
        var targets = all.filter { $0.mac == entry.mac }
        if targets.isEmpty { targets = [entry] }
        for t in targets {
            try await submit("del.cgi?RequestFile=\(p)", params: [(t.domain, "")], tokenPage: p)
        }
        // Ro'yxat bo'shab qolsa, filtrni o'chiramiz (router avvalgi holatiga qaytadi).
        let rest = wifi ? try await wifiFilter() : try await lanFilter()
        if rest.entries.isEmpty && rest.enabled {
            try await setFilterEnabled(wifi: wifi, enabled: false, tokenPage: p)
        }
    }

    /// Shu Mac'ning IPv4 manzillari (o'zini bloklab qo'ymaslik uchun).
    nonisolated static func localIPv4s() -> Set<String> {
        var result = Set<String>()
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let sa = p.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                result.insert(String(cString: host))
            }
        }
        return result
    }

    func reboot() async throws {
        try await submit("set.cgi?x=InternetGatewayDevice.X_HW_DEBUG.SMP.DM.ResetBoard&RequestFile=../CustomApp/mainpage.asp",
                         params: [], tokenPage: "CustomApp/mainpage.asp")
    }
}
