import Foundation
import SwiftUI

struct ConnectedDevice: Identifiable, Hashable {
    var id: String { mac }
    let domain: String
    let ip: String
    let mac: String
    let port: String        // "SSID1", "LAN2" ...
    let portType: String    // "WIFI" / "ETH"
    let online: Bool
    let connectedTime: String
    let hostName: String
    let alias: String
    var leaseRemaining: Int = 0   // DHCP ijarasining qolgan soniyalari
    var userType: String = "0"    // routerdagi UserSpecifiedDeviceType (o'zgartirmay qaytaramiz)
    /// Router ulanishsiz bo'lganda shu Mac'da saqlangan zaxira nom.
    var customName: String? = nil
    /// Routerda qo'yilgan nom (alias) bormi.
    var hasAlias: Bool { alias != "" && alias != "--" }
    /// Qurilmaning o'zi aytgan asl nomi (hostname) yoki MAC.
    var originalName: String { hostName != "" && hostName != "--" ? hostName : mac.uppercased() }
    var routerName: String { hasAlias ? alias : originalName }
    var isRenamed: Bool { customName != nil || hasAlias }
    var name: String {
        if let c = customName, !c.isEmpty { return c }
        if alias != "" && alias != "--" { return alias }
        if hostName != "" && hostName != "--" { return hostName }
        return mac.uppercased()
    }
    var isWifi: Bool { portType.uppercased() == "WIFI" }

    /// Nomiga qarab qurilma turini taxmin qiladi: (SF Symbol, rang).
    var kind: (icon: String, color: Color, label: String) {
        let n = (alias + " " + hostName).lowercased()
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        if has("iphone") { return ("iphone", .blue, "iPhone") }
        if has("ipad", "tab") { return ("ipad", .indigo, tr("Planshet", "Tablet")) }
        if has("macbook", "laptop", "notebook", "-pc", "desktop", "windows", "imac", "mac") { return ("laptopcomputer", .gray, tr("Kompyuter", "Computer")) }
        if has("watch") { return ("applewatch", .pink, tr("Soat", "Watch")) }
        if has("tv", "webos", "bravia", "androidtv", "smarttv") { return ("tv", .purple, tr("Televizor", "TV")) }
        if has("laundry", "washer", "wash") { return ("washer", .teal, tr("Kir mashina", "Washer")) }
        if has("fridge", "refrig") { return ("refrigerator", .cyan, tr("Muzlatkich", "Fridge")) }
        if has("air", "conditioner", "ac_") { return ("air.conditioner.horizontal", .cyan, tr("Konditsioner", "Air conditioner")) }
        if has("vacuum", "robot", "roborock") { return ("fan", .mint, tr("Robot", "Robot")) }
        if has("yandex", "station", "alisa", "speaker", "echo", "homepod") { return ("homepod", .orange, tr("Kolonka", "Speaker")) }
        if has("printer", "print", "epson", "canon", "hp") { return ("printer", .brown, tr("Printer", "Printer")) }
        if has("cam", "ipc", "ezviz", "hikvision", "imou") { return ("video", .red, tr("Kamera", "Camera")) }
        if has("playstation", "ps4", "ps5", "xbox", "nintendo") { return ("gamecontroller", .green, tr("O'yin konsoli", "Game console")) }
        if has("android", "galaxy", "samsung", "redmi", "xiaomi", "poco", "huawei", "a21", "a16", "a02", "a52", "a32", "honor", "oppo", "vivo", "realme", "pixel", "phone") { return ("smartphone", .green, tr("Telefon", "Phone")) }
        return (isWifi ? "wifi" : "cable.connector", .secondary, tr("Qurilma", "Device"))
    }
    /// "SSID5" -> 5
    var ssidInstance: Int? { isWifi ? Int(port.filter(\.isNumber)) : nil }
}

struct WlanNetwork: Identifiable, Hashable {
    var id: String { domain }
    let domain: String          // InternetGatewayDevice.LANDevice.1.WLANConfiguration.N
    let ifName: String          // ath0
    var enabled: Bool
    var ssid: String
    var advertised: Bool        // false = yashirin
    var maxClients: Int
    var wmm: Bool
    var beaconType: String
    var encryption: String      // AESEncryption ...
    var password: String
    var radio: String           // ...WiFi.Radio.1 / .2
    var standard: String        // 11bgn / 11ac
    var instance: Int { Int(domain.split(separator: ".").last ?? "") ?? 0 }
    var band: String { radio.hasSuffix(".2") ? "5 GHz" : "2.4 GHz" }
    /// 1 va 5 — asosiy tarmoqlar, qolganlari qo'shimcha (mehmon).
    var isPrimary: Bool { instance == 1 || instance == 5 }
}

struct MacFilterEntry: Identifiable, Hashable {
    var id: String { domain }
    let domain: String
    let mac: String
    let ssid: String?   // Wi-Fi filtri uchun
}

struct OpticInfo {
    var linkStatus = ""
    var txPower = ""
    var rxPower = ""
    var voltage = ""
    var temperature = ""
    var bias = ""
    var rxValue: Double? { Double(rxPower.trimmingCharacters(in: .whitespaces)) }
    /// GPON uchun odatiy diapazon: -8 ... -27 dBm
    /// 0 noma'lum, 1 juda kuchli, 2 yaxshi, 3 chegarada, 4 yomon
    var rxLevel: Int {
        guard let v = rxValue else { return 0 }
        if v > -8 { return 1 }
        if v >= -25 { return 2 }
        if v >= -27 { return 3 }
        return 4
    }
    var rxQuality: String {
        switch rxLevel {
        case 1: return tr("juda kuchli", "very strong")
        case 2: return tr("yaxshi", "good")
        case 3: return tr("chegarada", "borderline")
        case 4: return tr("yomon", "poor")
        default: return tr("noma'lum", "unknown")
        }
    }
}

struct WanInfo {
    var name = ""
    var status = ""
    var ip = ""
    var gateway = ""
    var uptimeSeconds = 0
    var connected: Bool { status == "Connected" }
}

struct DeviceInfo {
    var model = ""
    var serial = ""
    var hardware = ""
    var software = ""
    var description = ""
}


/// Radio (2.4 / 5 GHz) darajasidagi sozlamalar — router saytidagi "Advanced" sahifasi.
struct RadioSettings: Identifiable, Hashable {
    var id: String { domain }
    let domain: String      // ...WLANConfiguration.1 (2.4) yoki .5 (5 GHz)
    var mode: String        // 11bgn, 11ac ...
    var channel: Int        // 0 = avtomatik
    var power: Int          // 100, 80, 60, 40, 20
    var width: Int          // 0 auto20/40, 1=20, 2=40, 3=80
    var is5G: Bool { (Int(domain.split(separator: ".").last ?? "") ?? 0) >= 5 }
    var band: String { is5G ? "5 GHz" : "2.4 GHz" }

    /// DFS bo'lmagan kanallar (CN hududi) — radar tekshiruvisiz, xavfsiz.
    var channelOptions: [Int] { is5G ? [0, 36, 40, 44, 48, 149, 153, 157, 161, 165] : [0] + Array(1...13) }
    var widthOptions: [(Int, String)] {
        is5G ? [(1, "20 MHz"), (2, "40 MHz"), (3, "80 MHz")]
             : [(0, tr("Avto 20/40 MHz", "Auto 20/40 MHz")), (1, "20 MHz"), (2, "40 MHz")]
    }
    var modeOptions: [(String, String)] {
        is5G ? [("11ac", "802.11a/n/ac"), ("11na", "802.11a/n"), ("11a", "802.11a")]
             : [("11bgn", "802.11b/g/n"), ("11gn", "802.11g/n"), ("11n", "802.11n")]
    }
}

/// Saqlangan router: nomi, manzili va login. Parol Keychain'da (account = id).
struct RouterProfile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var host: String
    var user: String
    var keychainAccount: String { id.uuidString }
}
