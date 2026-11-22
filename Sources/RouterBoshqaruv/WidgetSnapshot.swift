import Foundation

/// Ilova va widget o'rtasidagi umumiy ma'lumot (JSON fayl orqali).
/// Fayl: ~/Library/Application Support/MyRouter/widget.json
struct WidgetSnapshot: Codable {
    var routerName: String
    var connected: Bool
    var devicesOnline: Int
    var devicesTotal: Int
    var wifiOnline: Int
    var rxPower: Double?
    var rxLevel: Int          // 0 noma'lum, 1 juda kuchli, 2 yaxshi, 3 chegarada, 4 yomon
    var temperature: Double?
    var uptimeSeconds: Int
    var lang: String
    var updated: Date

    static var realHome: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }
    static var fileURL: URL {
        URL(fileURLWithPath: realHome + "/Library/Application Support/MyRouter/widget.json")
    }

    static func load() -> WidgetSnapshot? {
        guard let d = try? Data(contentsOf: fileURL) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(WidgetSnapshot.self, from: d)
    }

    func save() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        guard let d = try? enc.encode(self) else { return }
        try? FileManager.default.createDirectory(at: Self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: Self.fileURL, options: .atomic)
    }

    static let sample = WidgetSnapshot(routerName: "Home router", connected: true, devicesOnline: 5, devicesTotal: 17,
                                       wifiOnline: 5, rxPower: -24.9, rxLevel: 2, temperature: 44, uptimeSeconds: 93_600,
                                       lang: "uz", updated: Date())
}
