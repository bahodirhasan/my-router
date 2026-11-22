import Foundation
import SwiftUI
import AppKit
import WidgetKit

@MainActor
final class AppState: ObservableObject {
    enum Phase { case login, connecting, ready }

    /// Saqlangan routerlar va hozir tanlangani.
    @Published var routers: [RouterProfile] = AppState.loadRouters() {
        didSet { AppState.saveRouters(routers) }
    }
    @Published var currentID: UUID? = UUID(uuidString: UserDefaults.standard.string(forKey: "currentRouter") ?? "") {
        didSet { UserDefaults.standard.set(currentID?.uuidString, forKey: "currentRouter") }
    }
    /// Login oynasi yangi router qo'shish uchun ochilganmi.
    @Published var addingRouter = false

    var current: RouterProfile? { routers.first { $0.id == currentID } ?? routers.first }
    var host: String { current?.host ?? "192.168.100.1" }
    var user: String { current?.user ?? "root" }

    private static func loadRouters() -> [RouterProfile] {
        if let d = UserDefaults.standard.data(forKey: "routers"),
           let list = try? JSONDecoder().decode([RouterProfile].self, from: d), !list.isEmpty { return list }
        // Eski versiyadan ko'chirish: bitta router (host/user) va Keychain'dagi parol.
        let ud = UserDefaults.standard
        let host = ud.string(forKey: "routerHost") ?? "192.168.100.1"
        let user = ud.string(forKey: "routerUser") ?? "root"
        guard let pwd = Keychain.load(account: user) else { return [] }
        let p = RouterProfile(name: tr("Uy routeri", "Home router"), host: host, user: user)
        Keychain.save(account: p.keychainAccount, password: pwd)
        ud.set(p.id.uuidString, forKey: "currentRouter")
        saveRouters([p])
        return [p]
    }
    private static func saveRouters(_ list: [RouterProfile]) {
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: "routers") }
    }

    @Published var phase: Phase = .login
    @Published var error: String?
    @Published var notice: String?
    @Published var busy = false

    @Published var devices: [ConnectedDevice] = []
    @Published var wlans: [WlanNetwork] = []
    @Published var radios: [RadioSettings] = []
    @Published var optic = OpticInfo()
    @Published var wan = WanInfo()
    @Published var info = DeviceInfo()
    @Published var wifiBlocked: [MacFilterEntry] = []
    @Published var lanBlocked: [MacFilterEntry] = []
    @Published var lastUpdate: Date?
    /// Jonli diagramma uchun: onlayn qurilmalar soni va optik signal tarixi.
    @Published var history: [Sample] = []
    /// Yon paneldagi tanlangan bo'lim (Holat kartasidan o'tish uchun ham).
    @Published var section: Section? = .status
    /// "uz" yoki "en"
    @Published var language: String = UserDefaults.standard.string(forKey: Lang.key) ?? "uz" {
        didSet { UserDefaults.standard.set(language, forKey: Lang.key) }
    }
    /// "system", "light", "dark"
    @Published var theme: String = UserDefaults.standard.string(forKey: "appTheme") ?? "system" {
        didSet { UserDefaults.standard.set(theme, forKey: "appTheme"); applyTheme() }
    }
    /// MAC -> oxirgi marta onlayn ko'rilgan vaqt (shu Mac'da saqlanadi).
    @Published var lastSeen: [String: Date] = (UserDefaults.standard.dictionary(forKey: "lastSeen") as? [String: Date]) ?? [:]

    /// MAC -> foydalanuvchi bergan nom va saralanganlar (shu Mac'da saqlanadi).
    @Published var deviceNames: [String: String] = (UserDefaults.standard.dictionary(forKey: "deviceNames") as? [String: String]) ?? [:]
    @Published var favorites: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "favoriteDevices") ?? [])

    func withNames(_ list: [ConnectedDevice]) -> [ConnectedDevice] {
        list.map { var d = $0; d.customName = deviceNames[d.mac.lowercased()]; return d }
    }
    /// Nomni routerning o'ziga yozadi; muvaffaqiyatli bo'lsa, shu Mac'dagi zaxira nom kerak emas.
    /// Bo'sh nom — asl nomga qaytaradi.
    func rename(_ d: ConnectedDevice, to newName: String) async {
        let n = String(newName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(31))
        let target = n == d.originalName ? "" : n
        let ok = await perform(target.isEmpty ? tr("\(d.originalName): asl nomi qaytarildi.", "\(d.originalName): original name restored.")
                                              : tr("Nom routerda saqlandi: \(target)", "Name saved on the router: \(target)")) {
            try await $0.setAlias(d, to: target)
        }
        if ok {
            deviceNames.removeValue(forKey: d.mac.lowercased())
            UserDefaults.standard.set(deviceNames, forKey: "deviceNames")
            devices = withNames(devices)
        }
    }
    func isFavorite(_ d: ConnectedDevice) -> Bool { favorites.contains(d.mac.lowercased()) }
    func toggleFavorite(_ d: ConnectedDevice) {
        let k = d.mac.lowercased()
        if favorites.contains(k) { favorites.remove(k) } else { favorites.insert(k) }
        UserDefaults.standard.set(Array(favorites), forKey: "favoriteDevices")
    }

    var routerURL: URL { URL(string: "http://\(host)/")! }
    func openRouterSite() { NSWorkspace.shared.open(routerURL) }

    func applyTheme() {
        switch theme {
        case "light": NSApp?.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp?.appearance = NSAppearance(named: .darkAqua)
        default: NSApp?.appearance = nil
        }
    }

    /// Qurilma oxirgi marta qachon onlayn bo'lgani. `estimated` — DHCP ijarasidan taxmin qilingan.
    func lastSeenInfo(_ d: ConnectedDevice) -> (date: Date, estimated: Bool)? {
        if let t = lastSeen[d.mac] { return (t, false) }
        // Ijara odatda 24 soat; har yangilanganda qayta boshlanadi.
        guard d.leaseRemaining > 0 else { return nil }
        let total = max(86400, d.leaseRemaining)
        return (Date().addingTimeInterval(-Double(total - d.leaseRemaining)), true)
    }

    /// Widget uchun holatni faylga yozadi va o'zgargan bo'lsa widgetlarni yangilaydi.
    private var lastWidgetKey = ""
    private func publishWidget() {
        let snap = WidgetSnapshot(routerName: current?.name ?? "Router", connected: wan.connected,
                                  devicesOnline: devices.filter(\.online).count, devicesTotal: devices.count,
                                  wifiOnline: devices.filter { $0.online && $0.isWifi }.count,
                                  rxPower: optic.rxValue, rxLevel: optic.rxLevel,
                                  temperature: Double(optic.temperature.trimmingCharacters(in: .whitespaces)),
                                  uptimeSeconds: wan.uptimeSeconds, lang: language, updated: Date())
        snap.save()
        let key = "\(snap.routerName)|\(snap.connected)|\(snap.devicesOnline)|\(snap.devicesTotal)|\(snap.rxLevel)|\(Int(snap.temperature ?? 0))|\(snap.lang)"
        if key != lastWidgetKey {
            lastWidgetKey = key
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func recordSeen() {
        let now = Date()
        for d in devices where d.online { lastSeen[d.mac] = now }
        UserDefaults.standard.set(lastSeen, forKey: "lastSeen")
    }

    struct Sample: Identifiable {
        let id = UUID()
        let time: Date
        let online: Int
        let rx: Double?
    }

    private(set) var client = RouterClient()
    private var timer: Timer?

    init() {
        DispatchQueue.main.async { [weak self] in self?.applyTheme() }
        if let p = current {
            currentID = p.id
            if Keychain.load(account: p.keychainAccount) != nil { Task { await connect(p, password: nil) } }
        }
    }

    /// Ulanish jarayoni (qo'shish oynasidagi indikator uchun).
    @Published var connecting = false
    /// Qo'shish oynasidagi xato (asosiy oynadagi alertdan alohida).
    @Published var addError: String?

    /// Routerga ulanadi. Muvaffaqiyatli bo'lsa profil ro'yxatga saqlanadi va tanlanadi.
    /// Avvalgi ulanish yangi login muvaffaqiyatli bo'lgandan keyingina yopiladi.
    func connect(_ profile: RouterProfile, password: String?) async {
        guard let pwd = password ?? Keychain.load(account: profile.keychainAccount) else {
            currentID = profile.id; phase = .login; return
        }
        let adding = addingRouter
        let wasReady = phase == .ready
        let old = client, oldHost = host
        if !adding { phase = .connecting }
        connecting = true
        error = nil; addError = nil
        defer { connecting = false }
        let c = RouterClient(host: profile.host)
        do {
            try await c.login(user: profile.user, password: pwd)
        } catch {
            if adding { addError = error.localizedDescription }
            else {
                self.error = error.localizedDescription
                // Boshqa routerga o'tish muvaffaqiyatsiz bo'lsa — hozirgisida qolamiz.
                phase = wasReady ? .ready : .login
            }
            return
        }
        timer?.invalidate()
        if wasReady && oldHost != profile.host { await old.logout() }
        Keychain.save(account: profile.keychainAccount, password: pwd)
        if let i = routers.firstIndex(where: { $0.id == profile.id }) { routers[i] = profile } else { routers.append(profile) }
        if currentID != profile.id { clearData() }
        currentID = profile.id
        client = c
        addingRouter = false
        phase = .ready
        await refreshAll()
        startTimer()
    }

    /// Boshqa saqlangan routerga o'tish.
    func switchTo(_ p: RouterProfile) async {
        guard p.id != current?.id || phase != .ready else { return }
        await connect(p, password: nil)
    }

    /// Yangi router qo'shish oynasini ochadi (hozirgi ulanish uzilmaydi, bekor qilsa qaytadi).
    func beginAddRouter() { addError = nil; addingRouter = true }
    func cancelAddRouter() { addingRouter = false }

    /// Routerni ro'yxatdan va Keychain'dan o'chiradi.
    func removeRouter(_ p: RouterProfile) async {
        Keychain.delete(account: p.keychainAccount)
        routers.removeAll { $0.id == p.id }
        if p.id == currentID {
            timer?.invalidate()
            await client.logout()
            clearData()
            currentID = routers.first?.id
            phase = .login
            if let n = routers.first { await connect(n, password: nil) }
        }
    }

    func rename(_ p: RouterProfile, to name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, let i = routers.firstIndex(where: { $0.id == p.id }) else { return }
        routers[i].name = n
    }

    private func clearData() {
        devices = []; wlans = []; radios = []; optic = OpticInfo(); wan = WanInfo(); info = DeviceInfo()
        wifiBlocked = []; lanBlocked = []; lastUpdate = nil; history = []
    }

    func logout() async {
        timer?.invalidate()
        await client.logout()
        if let p = current { Keychain.delete(account: p.keychainAccount) }
        phase = .login
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshLive() }
        }
    }

    /// Tez-tez o'zgaradigan ma'lumotlar: holat va qurilmalar.
    func refreshLive() async {
        guard phase == .ready else { return }
        do {
            async let d = client.devices()
            async let o = client.optic()
            async let w = client.wan()
            devices = try await withNames(d).sorted { ($0.online ? 0 : 1, $0.name.lowercased()) < ($1.online ? 0 : 1, $1.name.lowercased()) }
            optic = try await o
            wan = try await w
            lastUpdate = Date()
            recordSeen()
            publishWidget()
            history.append(Sample(time: Date(), online: devices.filter(\.online).count, rx: optic.rxValue))
            if history.count > 90 { history.removeFirst(history.count - 90) }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func refreshAll() async {
        await refreshLive()
        do {
            wlans = try await client.wlans()
            radios = try await client.radios()
            info = try await client.deviceInfo()
            wifiBlocked = try await client.wifiFilter().entries
            lanBlocked = try await client.lanFilter().entries
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Amalni bajaradi, natijani ko'rsatadi va ma'lumotni yangilaydi.
    @discardableResult
    func perform(_ success: String, _ op: @escaping (RouterClient) async throws -> Void) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            try await op(client)
            notice = success
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await refreshAll()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func isBlocked(_ d: ConnectedDevice) -> MacFilterEntry? {
        (wifiBlocked + lanBlocked).first { $0.mac == d.mac }
    }

    func deviceName(forMac mac: String) -> String {
        devices.first { $0.mac == mac }?.name ?? mac.uppercased()
    }

    /// Bir nechta qurilmani ketma-ket bloklaydi.
    func blockMany(_ list: [ConnectedDevice]) async {
        guard !list.isEmpty else { return }
        await perform(tr("\(list.count) ta qurilma bloklandi.", "\(list.count) devices blocked.")) { c in
            for d in list { try await c.block(d) }
        }
    }
}
