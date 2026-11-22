import SwiftUI

/// Dock yoki widget orqali qayta ochilganda oyna yo'q bo'lsa — uni ko'rsatadi.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { for w in sender.windows where w.canBecomeMain { w.makeKeyAndOrderFront(nil); return false } }
        return true
    }
}

@main
struct RouterBoshqaruvApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var app = AppState()

    init() {
        if CommandLine.arguments.contains("--selftest") {
            SelfTest.run()
        }
        if CommandLine.arguments.contains("--guesttest") {
            SelfTest.guestTest()
        }
        if CommandLine.arguments.contains("--reblockall") {
            SelfTest.reblockAll()
        }
        if let i = CommandLine.arguments.firstIndex(of: "--radiopower"), CommandLine.arguments.count > i + 1, let v = Int(CommandLine.arguments[i + 1]) {
            SelfTest.radioPower(v)
        }
        if CommandLine.arguments.contains("--filtercheck") {
            SelfTest.filterCheck()
        }
        if let i = CommandLine.arguments.firstIndex(of: "--blocktest"), CommandLine.arguments.count > i + 1 {
            SelfTest.blockTest(nameContains: CommandLine.arguments[i + 1])
        }
    }

    var body: some Scene {
        WindowGroup("My Router") {
            Group {
                if app.phase == .ready { MainView() } else { LoginView() }
            }
            .environmentObject(app)
            .onOpenURL { _ in NSApp.activate(ignoringOtherApps: true) }
            // Widget havolasi mavjud oynada ochiladi — yangi oyna yaratilmaydi.
            .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .handlesExternalEvents(matching: ["*"])
        .defaultSize(width: 1000, height: 680)
    }
}

/// Faqat o'qiydigan tekshiruv: `RouterBoshqaruv --selftest` (parol Keychain'dan olinadi).
enum SelfTest {
    static func run() {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            let user = UserDefaults.standard.string(forKey: "routerUser") ?? "root"
            guard let pwd = Keychain.load(account: user) else { print("Keychain'da parol yo'q"); exit(2) }
            let c = RouterClient()
            do {
                try await c.login(user: user, password: pwd)
                print("login OK")
                let d = try await c.devices(); print("devices:", d.count, "online:", d.filter(\.online).count, "wifi:", d.filter(\.isWifi).count)
                let w = try await c.wlans(); print("wlans:", w.map { "\($0.instance) \($0.band) en=\($0.enabled) max=\($0.maxClients) std=\($0.standard) pwlen=\($0.password.count)" })
                let o = try await c.optic(); print("optic:", o.linkStatus, o.rxPower, o.txPower, o.temperature)
                let wan = try await c.wan(); print("wan:", wan.name, wan.status, "ip?", !wan.ip.isEmpty, "uptime", wan.uptimeSeconds)
                let i = try await c.deviceInfo(); print("info:", i.model, i.software)
                let wf = try await c.wifiFilter(); print("wifiFilter:", wf.enabled, wf.policy, wf.entries.count)
                let lf = try await c.lanFilter(); print("lanFilter:", lf.enabled, lf.policy, lf.entries.count)
                await c.logout()
            } catch { print("XATO:", error.localizedDescription) }
            sem.signal()
        }
        sem.wait()
        exit(0)
    }

    /// Bitta qurilmani bloklab, darhol ochadi va filtrni avvalgi holatiga qaytaradi.
    /// Faqat o'qiydi: router MAC filtri holati va bloklangan qurilmalarning hozirgi holati.
    static func filterCheck() {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            let user = UserDefaults.standard.string(forKey: "routerUser") ?? "root"
            guard let pwd = Keychain.load(account: user) else { print("Keychain'da parol yo'q"); exit(2) }
            let c = RouterClient()
            do {
                try await c.login(user: user, password: pwd)
                let devs = try await c.devices()
                func show(_ e: MacFilterEntry) -> String {
                    let d = devs.first { $0.mac == e.mac }
                    return "  \(d?.name ?? "?") [\(e.ssid ?? "LAN")] router holati: \(d.map { $0.online ? "ONLINE" : "offline" } ?? "ro'yxatda yo'q") port=\(d?.port ?? "-")"
                }
                let wf = try await c.wifiFilter()
                print("Wi-Fi filtr: yoqilgan=\(wf.enabled) rejim=\(wf.policy == "0" ? "qora ro'yxat" : "OQ RO'YXAT(!)") yozuvlar=\(wf.entries.count)")
                wf.entries.forEach { print(show($0)) }
                let lf = try await c.lanFilter()
                print("LAN filtr: yoqilgan=\(lf.enabled) rejim=\(lf.policy == "0" ? "qora ro'yxat" : "OQ RO'YXAT(!)") yozuvlar=\(lf.entries.count)")
                lf.entries.forEach { print(show($0)) }
                await c.logout()
            } catch { print("XATO:", error.localizedDescription) }
            sem.signal()
        }
        sem.wait(); exit(0)
    }

    /// Wi-Fi qora ro'yxatidagi har bir qurilmani routerdagi barcha SSID'larga kengaytiradi.
    static func reblockAll() {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            let user = UserDefaults.standard.string(forKey: "routerUser") ?? "root"
            guard let pwd = Keychain.load(account: user) else { print("Keychain'da parol yo'q"); exit(2) }
            let c = RouterClient()
            do {
                try await c.login(user: user, password: pwd)
                let devs = try await c.devices()
                let local = RouterClient.localIPv4s()
                var seen = Set<String>()
                for e in try await c.wifiFilter().entries where seen.insert(e.mac).inserted {
                    let d = devs.first { $0.mac == e.mac } ?? ConnectedDevice(domain: "", ip: "", mac: e.mac, port: e.ssid?.replacingOccurrences(of: "-", with: "") ?? "SSID1", portType: "WIFI", online: false, connectedTime: "", hostName: "", alias: "")
                    guard !local.contains(d.ip) else { print("o'tkazildi (shu Mac)"); continue }
                    let blockDev = ConnectedDevice(domain: d.domain, ip: d.ip, mac: d.mac, port: d.port, portType: "WIFI", online: d.online, connectedTime: d.connectedTime, hostName: d.hostName, alias: d.alias)
                    try await c.block(blockDev)
                    print("OK:", d.name)
                }
                await c.logout()
            } catch { print("XATO:", error.localizedDescription) }
            sem.signal()
        }
        sem.wait(); exit(0)
    }

    /// 2.4 GHz signal kuchini o'rnatadi va qayta o'qib tekshiradi.
    static func radioPower(_ value: Int) {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            let user = UserDefaults.standard.string(forKey: "routerUser") ?? "root"
            guard let pwd = Keychain.load(account: user) else { print("Keychain'da parol yo'q"); exit(2) }
            let c = RouterClient()
            do {
                try await c.login(user: user, password: pwd)
                let before = try await c.radios()
                before.forEach { print("oldin:", $0.band, "kanal=\($0.channel) kenglik=\($0.width) kuch=\($0.power) \($0.mode)") }
                guard var r = before.first(where: { !$0.is5G }) else { print("2.4 topilmadi"); exit(1) }
                r.power = value
                try await c.saveRadio(r)
                try await Task.sleep(nanoseconds: 4_000_000_000)
                let after = try await c.radios()
                after.forEach { print("keyin:", $0.band, "kanal=\($0.channel) kenglik=\($0.width) kuch=\($0.power) \($0.mode)") }
                await c.logout()
            } catch { print("XATO:", error.localizedDescription) }
            sem.signal()
        }
        sem.wait(); exit(0)
    }

    static func blockTest(nameContains: String) {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            let user = UserDefaults.standard.string(forKey: "routerUser") ?? "root"
            guard let pwd = Keychain.load(account: user) else { print("Keychain'da parol yo'q"); exit(2) }
            let c = RouterClient()
            do {
                try await c.login(user: user, password: pwd)
                let devs = try await c.devices()
                guard let d = devs.first(where: { $0.name.localizedCaseInsensitiveContains(nameContains) }) else {
                    print("Qurilma topilmadi:", nameContains); exit(1)
                }
                print("Qurilma:", d.name, "port:", d.port, "online:", d.online)
                let before = d.isWifi ? try await c.wifiFilter() : try await c.lanFilter()
                print("OLDIN filtr: enabled=\(before.enabled) policy=\(before.policy) entries=\(before.entries.count)")
                try await c.block(d)
                let after = d.isWifi ? try await c.wifiFilter() : try await c.lanFilter()
                let entry = after.entries.first { $0.mac == d.mac }
                print("BLOKDAN KEYIN: enabled=\(after.enabled) policy=\(after.policy) entries=\(after.entries.count) qurilma ro'yxatda=\(entry != nil) ssid=\(entry?.ssid ?? "-")")
                let still = try await c.devices().count
                print("Mac routerga hali ulanganmi:", still > 0 ? "HA" : "YO'Q")
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if let e = entry { try await c.unblock(e) }
                if !before.enabled {
                    // Filtr avval o'chiq edi — o'chiq holatga qaytaramiz.
                    let p = d.isWifi ? "html/bbsp/wlanmacfilter/wlanmacfilter.asp" : "html/bbsp/macfilter/macfilter.asp"
                    try await c.setFilterEnabled(wifi: d.isWifi, enabled: false, tokenPage: p)
                }
                let fin = d.isWifi ? try await c.wifiFilter() : try await c.lanFilter()
                print("OCHILGANDAN KEYIN: enabled=\(fin.enabled) policy=\(fin.policy) entries=\(fin.entries.count)")
                print("natija:", entry != nil && after.enabled && after.policy == "0" && fin.entries.isEmpty == before.entries.isEmpty && fin.enabled == before.enabled ? "OK" : "TEKSHIRING")
                await c.logout()
            } catch { print("XATO:", error.localizedDescription) }
            sem.signal()
        }
        sem.wait()
        exit(0)
    }

    /// Mehmon SSID: yaratish -> nomini o'zgartirish -> o'chirish. Asosiy tarmoqlarga tegmaydi.
    static func guestTest() {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            let user = UserDefaults.standard.string(forKey: "routerUser") ?? "root"
            guard let pwd = Keychain.load(account: user) else { print("Keychain'da parol yo'q"); exit(2) }
            let c = RouterClient()
            func show(_ label: String) async throws -> [WlanNetwork] {
                let w = try await c.wlans()
                print(label, w.map { "#\($0.instance) '\($0.ssid)' en=\($0.enabled) adv=\($0.advertised) max=\($0.maxClients) beacon=\($0.beaconType) pwlen=\($0.password.count) \($0.band)" })
                return w
            }
            do {
                try await c.login(user: user, password: pwd)
                let before = try await show("OLDIN:")
                let primaryBefore = before.filter(\.isPrimary)
                try await c.createGuest(ssid: "Test-Mehmon", password: "testmehmon123", maxClients: 3, band5G: false)
                let afterCreate = try await show("YARATILGANDAN KEYIN:")
                guard var g = afterCreate.first(where: { $0.ssid == "Test-Mehmon" }) else { print("XATO: mehmon SSID topilmadi"); exit(1) }
                print("create:", g.enabled && g.password == "testmehmon123" && g.maxClients == 3 ? "OK" : "QISMAN")
                g.ssid = "Test-Mehmon2"; g.maxClients = 4
                try await c.saveWlan(g)
                let afterEdit = try await show("TAHRIRDAN KEYIN:")
                print("edit:", afterEdit.contains { $0.ssid == "Test-Mehmon2" && $0.maxClients == 4 } ? "OK" : "XATO")
                if let g2 = afterEdit.first(where: { $0.domain == g.domain }) { try await c.deleteWlan(g2) }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                let afterDelete = try await show("O'CHIRILGANDAN KEYIN:")
                print("delete:", afterDelete.contains { $0.domain == g.domain } ? "XATO" : "OK")
                print("asosiy tarmoqlar o'zgarmadi:", afterDelete.filter(\.isPrimary) == primaryBefore ? "HA" : "YO'Q!")
                await c.logout()
            } catch { print("XATO:", error.localizedDescription) }
            sem.signal()
        }
        sem.wait()
        exit(0)
    }
}
