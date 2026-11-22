import WidgetKit
import SwiftUI

// MARK: - Ma'lumot

struct Entry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), snap: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), snap: WidgetSnapshot.load() ?? .sample))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let e = Entry(date: Date(), snap: WidgetSnapshot.load())
        completion(Timeline(entries: [e], policy: .after(Date().addingTimeInterval(5 * 60))))
    }
}

// MARK: - Palitra (ilovadagi Brand bilan bir xil)

enum W {
    static let blue   = [Color(red: 0.18, green: 0.42, blue: 1.00), Color(red: 0.48, green: 0.36, blue: 1.00)]
    static let green  = [Color(red: 0.13, green: 0.83, blue: 0.60), Color(red: 0.09, green: 0.71, blue: 0.91)]
    static let pink   = [Color(red: 1.00, green: 0.30, blue: 0.55), Color(red: 1.00, green: 0.42, blue: 0.24)]
    static let orange = [Color(red: 1.00, green: 0.60, blue: 0.12), Color(red: 1.00, green: 0.82, blue: 0.25)]
    static let ink    = [Color(red: 0.07, green: 0.07, blue: 0.10), Color(red: 0.13, green: 0.13, blue: 0.18)]
    static func g(_ c: [Color]) -> LinearGradient { LinearGradient(colors: c, startPoint: .topLeading, endPoint: .bottomTrailing) }
    static func display(_ s: CGFloat) -> Font { .system(size: s, weight: .black, design: .rounded) }
}

extension WidgetSnapshot {
    var en: Bool { lang == "en" }
    func t(_ uz: String, _ e: String) -> String { en ? e : uz }
    var stale: Bool { Date().timeIntervalSince(updated) > 15 * 60 }
    var signalColors: [Color] { rxLevel == 4 ? W.pink : (rxLevel == 3 ? W.orange : W.green) }
    var signalText: String {
        switch rxLevel {
        case 1: return t("juda kuchli", "very strong")
        case 2: return t("yaxshi", "good")
        case 3: return t("chegarada", "borderline")
        case 4: return t("yomon", "poor")
        default: return "—"
        }
    }
    var statusText: String { connected ? t("Internet bor", "Online") : t("Internet yo'q", "Offline") }
    var rxText: String { rxPower.map { String(format: "%.1f", $0) } ?? "—" }
    var tempText: String { temperature.map { "\(Int($0))°" } ?? "—" }
    var uptimeText: String {
        let d = uptimeSeconds / 86400, h = (uptimeSeconds % 86400) / 3600, m = (uptimeSeconds % 3600) / 60
        if d > 0 { return en ? "\(d)d \(h)h" : "\(d)k \(h)s" }
        return en ? "\(h)h \(m)m" : "\(h)s \(m)d"
    }
    var updatedText: String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return t("Yangilandi ", "Updated ") + f.string(from: updated)
    }
}

/// Ma'lumot yo'q bo'lsa — ilovani ochishni so'raydi.
struct NoDataView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "wifi.router.fill").font(.system(size: 28, weight: .bold)).foregroundStyle(W.g(W.blue))
            Text("My Router").font(W.display(15)).foregroundStyle(.white)
            Text("Ilovani oching · Open the app").font(.caption2).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct StaleBadge: View {
    let s: WidgetSnapshot
    var body: some View {
        if s.stale {
            Label(s.t("Ilova yopiq", "App closed"), systemImage: "moon.zzz.fill")
                .font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
        } else {
            Text(s.updatedText).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.5))
        }
    }
}

struct Glossy: View {
    var colors: [Color]
    var size: CGFloat
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [.white.opacity(0.9), colors[0], colors[1].opacity(0.9)],
                                 center: UnitPoint(x: 0.32, y: 0.28), startRadius: 1, endRadius: size * 0.7))
            .frame(width: size, height: size)
    }
}

struct Tri: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath() }
    }
}

/// Doira / kvadrat / uchburchak / romb belgisi
struct Glyph: View {
    let n: Int
    var size: CGFloat = 12
    var body: some View {
        Group {
            switch n {
            case 0: Circle().fill(.white)
            case 1: RoundedRectangle(cornerRadius: size * 0.2).fill(.white)
            case 2: Tri().fill(.white)
            default: RoundedRectangle(cornerRadius: size * 0.15).fill(.white).rotationEffect(.degrees(45)).scaleEffect(0.75)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 1. Gradient kartalar

struct TilesView: View {
    @Environment(\.widgetFamily) var envFamily
    var forced: WidgetFamily? = nil
    var family: WidgetFamily { forced ?? envFamily }
    let s: WidgetSnapshot

    struct Tile { let glyph: Int; let colors: [Color]; let value: String; let label: String }
    var tiles: [Tile] {
        [Tile(glyph: 0, colors: s.connected ? W.blue : W.pink, value: s.connected ? "ON" : "OFF", label: "Internet"),
         Tile(glyph: 1, colors: W.green, value: "\(s.devicesOnline)", label: s.t("qurilma", "devices")),
         Tile(glyph: 2, colors: s.signalColors, value: s.rxText, label: "dBm"),
         Tile(glyph: 3, colors: W.orange, value: s.tempText, label: s.t("harorat", "temp"))]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(s.routerName).font(W.display(13)).foregroundStyle(.white).lineLimit(1)
                Spacer()
                if family != .systemSmall { StaleBadge(s: s) }
            }
            if family == .systemSmall {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow { tile(tiles[0]); tile(tiles[1]) }
                    GridRow { tile(tiles[2]); tile(tiles[3]) }
                }
            } else {
                HStack(spacing: 8) { ForEach(0..<4, id: \.self) { tile(tiles[$0]) } }
            }
        }
    }

    func tile(_ t: Tile) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Glyph(n: t.glyph, size: family == .systemSmall ? 9 : 12).opacity(0.95)
            Spacer(minLength: 0)
            Text(t.value).font(W.display(family == .systemSmall ? 15 : 20)).foregroundStyle(.white)
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(t.label).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
        }
        .padding(family == .systemSmall ? 7 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(W.g(t.colors), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - 2. Katta raqam (Bold)

struct BoldView: View {
    @Environment(\.widgetFamily) var envFamily
    var forced: WidgetFamily? = nil
    var family: WidgetFamily { forced ?? envFamily }
    let s: WidgetSnapshot

    var body: some View {
        ZStack(alignment: .topLeading) {
            // bezak
            Glossy(colors: s.connected ? W.blue : W.pink, size: family == .systemSmall ? 58 : 78)
                .offset(x: family == .systemSmall ? 92 : 96, y: family == .systemSmall ? -14 : 22)
            Glossy(colors: W.orange, size: 22)
                .offset(x: family == .systemSmall ? 80 : 150, y: family == .systemSmall ? 46 : 12)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 5) {
                        Circle().fill(s.connected ? Color.green : Color.red).frame(width: 7, height: 7)
                        Text(s.statusText).font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer(minLength: 0)
                    Text("\(s.devicesOnline)")
                        .font(W.display(family == .systemSmall ? 54 : 64))
                        .foregroundStyle(W.g([.white, Color(red: 0.75, green: 0.8, blue: 1)]))
                        .minimumScaleFactor(0.5)
                    Text(s.t("qurilma onlayn", "devices online")).font(W.display(12)).foregroundStyle(.white)
                    Text(s.routerName).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                if family != .systemSmall {
                    Spacer()
                    VStack(alignment: .leading, spacing: 7) {
                        row("clock.fill", W.blue, s.uptimeText, s.t("uzluksiz", "uptime"))
                        row("light.beacon.max.fill", s.signalColors, s.rxText, s.signalText)
                        row("thermometer.medium", W.orange, s.tempText, s.t("optik modul", "optic"))
                        StaleBadge(s: s)
                    }
                    .frame(width: 140, alignment: .leading)
                }
            }
        }
    }

    func row(_ icon: String, _ c: [Color], _ v: String, _ l: String) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(W.g(c)).frame(width: 22, height: 22)
                .overlay(Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(.white))
            VStack(alignment: .leading, spacing: 0) {
                Text(v).font(W.display(13)).foregroundStyle(.white)
                Text(l).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

// MARK: - 3. Halqalar (Ring)

struct Ring: View {
    let value: Double
    let colors: [Color]
    let text: String
    let caption: String
    var size: CGFloat
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(colors[0].opacity(0.18), lineWidth: size * 0.12)
                Circle().trim(from: 0, to: max(0.02, min(1, value)))
                    .stroke(AngularGradient(colors: colors + [colors[0]], center: .center), style: StrokeStyle(lineWidth: size * 0.12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(text).font(W.display(size * 0.26)).foregroundStyle(.white).minimumScaleFactor(0.5).lineLimit(1).padding(size * 0.12)
            }
            .frame(width: size, height: size)
            Text(caption).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
    }
}

struct RingsView: View {
    @Environment(\.widgetFamily) var envFamily
    var forced: WidgetFamily? = nil
    var family: WidgetFamily { forced ?? envFamily }
    let s: WidgetSnapshot

    var devFrac: Double { s.devicesTotal == 0 ? 0 : Double(s.devicesOnline) / Double(s.devicesTotal) }
    var sigFrac: Double { guard let r = s.rxPower else { return 0 }; return min(1, max(0, (r + 30) / 22)) }
    var tempFrac: Double { min(1, max(0, (s.temperature ?? 0) / 85)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle().fill(s.connected ? Color.green : Color.red).frame(width: 7, height: 7)
                Text(s.routerName).font(W.display(12)).foregroundStyle(.white).lineLimit(1)
                Spacer()
                if family != .systemSmall { StaleBadge(s: s) }
            }
            if family == .systemSmall {
                Spacer(minLength: 0)
                HStack { Spacer(); Ring(value: devFrac, colors: W.blue, text: "\(s.devicesOnline)", caption: s.t("qurilma onlayn", "devices online"), size: 84); Spacer() }
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                HStack {
                    Ring(value: devFrac, colors: W.blue, text: "\(s.devicesOnline)", caption: s.t("qurilma", "devices"), size: 70)
                    Spacer()
                    Ring(value: sigFrac, colors: s.signalColors, text: s.rxText, caption: "dBm · " + s.signalText, size: 70)
                    Spacer()
                    Ring(value: tempFrac, colors: W.orange, text: s.tempText, caption: s.t("harorat", "temperature"), size: 70)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - Widgetlar

struct Container<Content: View>: View {
    let entry: Entry
    let content: (WidgetSnapshot) -> Content
    var body: some View {
        Group {
            if let s = entry.snap { content(s) } else { NoDataView() }
        }
        .containerBackground(for: .widget) { W.g(W.ink) }
        // Bosilganda ilova oynasini ochadi (ilova oynasiz ishlab turgan bo'lsa ham).
        .widgetURL(URL(string: "myrouter://open"))
    }
}

struct TilesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RouterTiles", provider: Provider()) { e in Container(entry: e) { TilesView(s: $0) } }
            .configurationDisplayName("Gradient kartalar")
            .description("Internet, qurilmalar, signal va harorat — rangli kartalarda.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct BoldWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RouterBold", provider: Provider()) { e in Container(entry: e) { BoldView(s: $0) } }
            .configurationDisplayName("Katta raqam")
            .description("Onlayn qurilmalar soni katta, qalin raqamda.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct RingsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RouterRings", provider: Provider()) { e in Container(entry: e) { RingsView(s: $0) } }
            .configurationDisplayName("Halqalar")
            .description("Qurilmalar, optik signal va harorat — gradient halqalarda.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct RouterWidgetBundle: WidgetBundle {
    var body: some Widget {
        TilesWidget()
        BoldWidget()
        RingsWidget()
    }
}
