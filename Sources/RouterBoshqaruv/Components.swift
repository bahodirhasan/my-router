import SwiftUI
import AppKit
import CoreImage.CIFilterBuiltins

// MARK: - Brend palitrasi (portfolio uslubi: to'q fon, yorqin gradientlar, geometrik shakllar)

enum Brand {
    static let blue   = [Color(red: 0.18, green: 0.42, blue: 1.00), Color(red: 0.48, green: 0.36, blue: 1.00)]
    static let green  = [Color(red: 0.13, green: 0.83, blue: 0.60), Color(red: 0.09, green: 0.71, blue: 0.91)]
    static let pink   = [Color(red: 1.00, green: 0.30, blue: 0.55), Color(red: 1.00, green: 0.42, blue: 0.24)]
    static let orange = [Color(red: 1.00, green: 0.60, blue: 0.12), Color(red: 1.00, green: 0.82, blue: 0.25)]
    static let ink    = [Color(red: 0.07, green: 0.07, blue: 0.10), Color(red: 0.13, green: 0.13, blue: 0.18)]

    static func gradient(_ c: [Color]) -> LinearGradient {
        LinearGradient(colors: c, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// Qalin, yumaloq sarlavha shrifti.
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .black, design: .rounded) }
}

/// Oraliqlar — faqat 8 lik shkaladan (ichki joylar uchun 4).
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let xl: CGFloat = 32
}

/// Matn ranglari: sof qora emas, uch daraja (sarlavha, ikkinchi darajali, o'chiq).
enum Ink {
    static func dyn(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
    static func hex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
    static let primary   = dyn(hex(0x1F2328), hex(0xE6EDF3))
    static let secondary = dyn(hex(0x59636E), hex(0x9198A1))
    static let tertiary  = dyn(hex(0x818B98), hex(0x6E7681))
    /// Sahifa foni va karta yuzasi
    static let page    = dyn(hex(0xF4F5F8), hex(0x0E0F13))
    static let surface = dyn(hex(0xFFFFFF), hex(0x17181E))
    static let hover   = dyn(hex(0xF0F2F5), hex(0x1F2028))
    static let line    = dyn(NSColor.black.withAlphaComponent(0.07), NSColor.white.withAlphaComponent(0.07))
}

/// Bo'lim ichidagi kichik sarlavha: tepasida ko'proq, pastida kamroq joy.
struct GroupTitle: View {
    let text: String
    var trailing: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(Ink.primary)
            if let trailing { Text(trailing).font(.callout).foregroundStyle(Ink.tertiary) }
            Spacer()
        }
        .padding(.top, Space.m).padding(.bottom, Space.xs)
    }
}

// MARK: - Animatsiyalar (macOS "Harakatni kamaytirish" sozlamasini hurmat qiladi)

/// Ko'rinishga silliq kirish: ozgina pastdan ko'tarilib paydo bo'ladi.
/// Animatsiya faqat shu ko'rinishning shaffofligi va siljishiga bog'langan — oynaning qolgan qismiga tarqalmaydi.
struct AppearIn: ViewModifier {
    var delay: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduce
    @LocalState private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduce ? 0 : 14)
            .animation(reduce ? .easeOut(duration: 0.15) : .spring(response: 0.5, dampingFraction: 0.85).delay(delay), value: shown)
            .onAppear { shown = true }
    }
}

/// Sekin suzib yuruvchi bezak. Vaqtga qarab hisoblanadi (TimelineView),
/// shuning uchun cheksiz animatsiya boshqa ko'rinishlarga yuqmaydi.
struct Floating: ViewModifier {
    var amount: CGFloat = 6
    var duration: Double = 3
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        if reduce {
            content
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                content.offset(y: CGFloat(sin(t * 2 * .pi / (duration * 2))) * amount)
            }
        }
    }
}

/// Sichqoncha ustiga kelganda karta ozgina ko'tariladi.
struct HoverLift: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @LocalState private var hover = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(hover && !reduce ? 1.015 : 1)
            .shadow(color: .black.opacity(hover ? 0.18 : 0), radius: hover ? 14 : 0, y: hover ? 6 : 0)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hover)
            .onHover { hover = $0 }
    }
}

extension View {
    func appearIn(_ delay: Double = 0) -> some View { modifier(AppearIn(delay: delay)) }
    func floating(_ amount: CGFloat = 6, duration: Double = 3) -> some View { modifier(Floating(amount: amount, duration: duration)) }
    func hoverLift() -> some View { modifier(HoverLift()) }
}

/// Yaltiroq "3D" shar — fon bezagi.
struct GlossyBlob: View {
    var colors: [Color] = Brand.blue
    var size: CGFloat = 60
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [.white.opacity(0.9), colors[0], colors[1].opacity(0.9)],
                                 center: UnitPoint(x: 0.32, y: 0.28), startRadius: 1, endRadius: size * 0.7))
            .frame(width: size, height: size)
            .shadow(color: colors[0].opacity(0.45), radius: size * 0.2, y: size * 0.1)
    }
}

/// Geometrik belgi: doira, kvadrat, uchburchak, romb.
struct GlyphShape: View {
    enum Kind { case circle, square, triangle, diamond }
    let kind: Kind
    var color: Color = .white
    var size: CGFloat = 14
    var body: some View {
        Group {
            switch kind {
            case .circle: Circle().fill(color)
            case .square: RoundedRectangle(cornerRadius: size * 0.18).fill(color)
            case .triangle: Triangle().fill(color)
            case .diamond: RoundedRectangle(cornerRadius: size * 0.15).fill(color).rotationEffect(.degrees(45)).scaleEffect(0.75)
            }
        }
        .frame(width: size, height: size)
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.midX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

// MARK: - iOS uslubidagi rangli ikonka plitkasi

struct IconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 28
    var colors: [Color]? = nil

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(colors: colors ?? [color.opacity(0.85), color], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .frame(width: size, height: size)
            .shadow(color: (colors?.first ?? color).opacity(0.3), radius: size * 0.08, y: size * 0.04)
    }
}

// MARK: - Karta foni

struct Card<Content: View>: View {
    var padding: CGFloat = Space.m
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.surface))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.line))
    }
}

/// Ro'yxat qatori: chiziq o'rniga bo'sh joy va hover fon bilan ajraladi.
struct ListRow<Content: View>: View {
    @ViewBuilder var content: Content
    @LocalState private var hover = false
    var body: some View {
        content
            .padding(.horizontal, Space.s + Space.xs).padding(.vertical, Space.s + Space.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover ? Ink.hover : .clear))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: hover)
            .onHover { hover = $0 }
    }
}

struct SectionHeader: View {
    let title: String
    let symbol: String
    let color: Color
    var subtitle: String? = nil
    var colors: [Color]? = nil
    var body: some View {
        HStack(spacing: Space.m) {
            IconTile(symbol: symbol, color: color, size: 48, colors: colors)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(Brand.display(32)).foregroundStyle(Ink.primary)
                if let subtitle { Text(subtitle).font(.callout).foregroundStyle(Ink.secondary) }
            }
        }
        .padding(.bottom, Space.s)
    }
}

// MARK: - Bo'sh holat kartasi

struct EmptyCard: View {
    let symbol: String
    let title: String
    let text: String
    var color: Color = .secondary
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        Card(padding: Space.xl) {
            VStack(spacing: Space.s) {
                Image(systemName: symbol).font(.system(size: 40, weight: .semibold)).foregroundStyle(color == .secondary ? Ink.tertiary : color)
                    .padding(.bottom, Space.xs)
                Text(title).font(Brand.display(18)).foregroundStyle(Ink.primary)
                if !text.isEmpty {
                    Text(text).foregroundStyle(Ink.secondary).multilineTextAlignment(.center).lineSpacing(4)
                        .frame(maxWidth: 420).fixedSize(horizontal: false, vertical: true)
                }
                if let actionTitle, let action {
                    Button(actionTitle, action: action).buttonStyle(.borderedProminent).padding(.top, Space.s)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Halqa ko'rsatkich

struct RingGauge: View {
    let value: Double          // 0...1
    let color: Color
    let title: String
    let valueText: String
    let caption: String
    var lineWidth: CGFloat = 12
    var colors: [Color]? = nil

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().stroke((colors?.first ?? color).opacity(0.15), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: max(0.001, min(1, value)))
                    .stroke(AngularGradient(colors: colors ?? [color.opacity(0.6), color], center: .center),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.8), value: value)
                VStack(spacing: 0) {
                    Text(valueText).font(Brand.display(22)).monospacedDigit()
                    Text(caption).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 112, height: 112)
            Text(title).font(.subheadline.weight(.medium))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Kichik "chip" yorliq

struct Chip: View {
    let text: String
    var color: Color = .secondary
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8).padding(.vertical, 3)
        .foregroundStyle(color == .secondary ? Color.secondary : color)
        .background((color == .secondary ? Color.secondary : color).opacity(0.14), in: Capsule())
    }
}

// MARK: - Wi-Fi QR kod (telefon kamerasi bilan skanerlab ulanish)

enum WifiQR {
    static func escape(_ s: String) -> String {
        var out = ""
        for c in s {
            if "\\;,:\"".contains(c) { out.append("\\") }
            out.append(c)
        }
        return out
    }

    static func image(ssid: String, password: String, hidden: Bool) -> NSImage? {
        let payload = "WIFI:T:WPA;S:\(escape(ssid));P:\(escape(password));H:\(hidden ? "true" : "false");;"
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let out = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        let rep = NSCIImageRep(ciImage: out)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }
}

struct QRCodeView: View {
    let ssid: String
    let password: String
    let hidden: Bool
    var body: some View {
        if let img = WifiQR.image(ssid: ssid, password: password, hidden: hidden) {
            Image(nsImage: img)
                .interpolation(.none)
                .resizable()
                .frame(width: 132, height: 132)
                .padding(10)
                .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.black.opacity(0.08)))
        }
    }
}

// MARK: - Wi-Fi signal kabi animatsiyali belgi (holat kartasi uchun)

struct PulseDot: View {
    let color: Color
    var body: some View {
        // Vaqtga qarab hisoblanadi — cheksiz animatsiya oynaning boshqa qismlariga yuqmaydi.
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let p = CGFloat(ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6)
            ZStack {
                Circle().fill(color.opacity(0.35)).frame(width: 18, height: 18)
                    .scaleEffect(0.8 + 0.8 * p).opacity(1 - p)
                Circle().fill(color).frame(width: 10, height: 10)
            }
        }
        .frame(width: 18, height: 18)
    }
}
