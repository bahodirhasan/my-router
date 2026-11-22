import SwiftUI
import Charts

// MARK: - Login

struct LoginView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Ink.page.ignoresSafeArea()
            VStack(spacing: Space.m) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 108, height: 108)
                    .shadow(color: Brand.blue[0].opacity(0.3), radius: 16, y: 8)
                    .appearIn()
                Text("My Router").font(Brand.display(34)).foregroundStyle(Ink.primary)
                Text(tr("Uydagi Huawei routeringizni Mac'dan boshqaring", "Manage your home Huawei router from your Mac")).foregroundStyle(Ink.secondary)
                    .padding(.bottom, Space.s)
                if app.routers.count > 1 {
                    // Saqlangan boshqa routerga tez o'tish.
                    Picker(tr("Router", "Router"), selection: Binding(get: { app.current?.id }, set: { id in
                        if let p = app.routers.first(where: { $0.id == id }) { Task { await app.switchTo(p) } }
                    })) {
                        ForEach(app.routers) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .frame(width: 300)
                }
                RouterForm(profile: app.current, error: app.error, busy: app.phase == .connecting) { p, pwd in
                    Task { await app.connect(p, password: pwd) }
                }
                .id(app.current?.id)
                Label(tr("Parol faqat shu Mac'ning Keychain'ida saqlanadi", "The password is stored only in this Mac's Keychain"), systemImage: "key.fill")
                    .font(.caption).foregroundStyle(Ink.tertiary)
            }
            .padding(Space.xl + 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            LanguagePicker().frame(width: 150).padding(16)
        }
        .frame(minWidth: 560, minHeight: 640)
    }
}

/// Router ma'lumotlari va parol formasi — birinchi kirishda va yangi router qo'shishda.
struct RouterForm: View {
    let profile: RouterProfile?
    var error: String?
    var busy: Bool
    var onCancel: (() -> Void)? = nil
    let onSubmit: (RouterProfile, String) -> Void

    @LocalState private var name = ""
    @LocalState private var host = ""
    @LocalState private var user = ""
    @LocalState private var password = ""
    @LocalState private var filled = false

    var body: some View {
        VStack(spacing: 16) {
            Card(padding: Space.l - 4) {
                VStack(spacing: Space.m) {
                    field("tag.fill", tr("Nomi", "Name")) { TextField(tr("Masalan: Ofis", "e.g. Office"), text: $name).textFieldStyle(.plain) }
                    field("network", tr("Router manzili", "Router address")) { TextField("192.168.100.1", text: $host).textFieldStyle(.plain) }
                    field("person.fill", tr("Foydalanuvchi", "Username")) { TextField("root", text: $user).textFieldStyle(.plain) }
                    field("lock.fill", tr("Parol", "Password")) { SecureField("••••••••", text: $password).textFieldStyle(.plain).onSubmit(submit) }
                }
            }
            .frame(width: 400)
            if let e = error {
                Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).frame(width: 380)
            }
            HStack(spacing: 12) {
                if let onCancel {
                    Button(tr("Bekor qilish", "Cancel"), action: onCancel).controlSize(.large).keyboardShortcut(.cancelAction)
                }
                Button(action: submit) {
                    Group {
                        if busy { ProgressView().controlSize(.small) } else { Text(profile == nil ? tr("Qo'shish va kirish", "Add and sign in") : tr("Kirish", "Sign in")).bold() }
                    }.frame(minWidth: 160, minHeight: 22)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(Brand.blue[0])
                .keyboardShortcut(.defaultAction)
                .disabled(password.isEmpty || host.trimmingCharacters(in: .whitespaces).isEmpty || busy)
            }
        }
        .onAppear {
            guard !filled else { return }
            filled = true
            name = profile?.name ?? ""
            host = profile?.host ?? "192.168.100.1"
            user = profile?.user ?? "root"
        }
    }

    @ViewBuilder func field<F: View>(_ icon: String, _ label: String, @ViewBuilder _ f: () -> F) -> some View {
        HStack(spacing: Space.m - 4) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.blue[0]).frame(width: 20)
            Text(label).frame(width: 110, alignment: .leading).foregroundStyle(Ink.secondary)
            f()
        }
    }

    private func submit() {
        guard !password.isEmpty, !busy else { return }
        let h = host.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "http://", with: "").replacingOccurrences(of: "https://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let n = name.trimmingCharacters(in: .whitespaces)
        var p = profile ?? RouterProfile(name: "", host: h, user: "")
        p.name = n.isEmpty ? h : n
        p.host = h
        p.user = user.trimmingCharacters(in: .whitespaces).isEmpty ? "root" : user.trimmingCharacters(in: .whitespaces)
        onSubmit(p, password)
    }
}

/// Yangi router qo'shish oynasi (sheet).
struct AddRouterSheet: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 16) {
            SectionHeader(title: tr("Router qo'shish", "Add router"), symbol: "plus", color: .blue,
                          subtitle: tr("Huawei ONT (EG8145 / HG8245 oilasi)", "Huawei ONT (EG8145 / HG8245 family)"))
            Text(tr("Mac shu routerning tarmog'iga ulangan bo'lishi kerak.", "Your Mac must be on that router's network."))
                .font(.callout).foregroundStyle(.secondary)
            RouterForm(profile: nil, error: app.addError, busy: app.connecting, onCancel: { app.cancelAddRouter() }) { p, pwd in
                Task { await app.connect(p, password: pwd) }
            }
        }
        .padding(28)
        .frame(width: 500)
    }
}

/// Yon paneldagi router almashtirgich.
struct RouterSwitcher: View {
    @EnvironmentObject var app: AppState
    @LocalState private var open = false
    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 10) {
                IconTile(symbol: "wifi.router.fill", color: .blue, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.current?.name ?? "Router").font(.callout.weight(.semibold)).lineLimit(1)
                    Text(app.host).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 4)
        .help(tr("Routerni almashtirish", "Switch router"))
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Routerlar", "Routers")).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 8)
                ForEach(app.routers) { r in
                    Button {
                        open = false
                        Task { await app.switchTo(r) }
                    } label: {
                        HStack(spacing: 10) {
                            IconTile(symbol: "wifi.router.fill", color: r.id == app.current?.id ? .blue : .gray, size: 24)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(r.name).font(.callout.weight(.medium))
                                Text(r.host).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if r.id == app.current?.id { Image(systemName: "checkmark").foregroundStyle(.blue) }
                        }
                        .padding(6).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Divider().padding(.vertical, 4)
                Button { open = false; app.beginAddRouter() } label: {
                    Label(tr("Router qo'shish…", "Add router…"), systemImage: "plus.circle.fill").padding(6).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button { open = false; app.section = .system } label: {
                    Label(tr("Routerlarni boshqarish", "Manage routers"), systemImage: "list.bullet").padding(6).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            .padding(10)
            .frame(width: 260)
        }
    }
}

/// Tizim bo'limidagi saqlangan routerlar ro'yxati.
struct RoutersCard: View {
    @EnvironmentObject var app: AppState
    @LocalState private var editing: UUID?
    @LocalState private var draft = ""
    @LocalState private var removing: RouterProfile?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: Space.m - 4) {
                    IconTile(symbol: "wifi.router.fill", color: .blue, size: 32, colors: Brand.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Routerlar", "Routers")).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(Ink.primary)
                        Text(tr("Bir nechta routerni saqlab, ular orasida almashing.", "Save several routers and switch between them.")).font(.callout).foregroundStyle(Ink.secondary)
                    }
                    Spacer()
                    Button { app.beginAddRouter() } label: { Label(tr("Router qo'shish", "Add router"), systemImage: "plus") }
                        .buttonStyle(.borderedProminent)
                }
                ForEach(app.routers) { r in
                    HStack(spacing: Space.s + 2) {
                        Image(systemName: r.id == app.current?.id ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(r.id == app.current?.id ? Color.green : Color.secondary)
                        if editing == r.id {
                            TextField("", text: $draft).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                                .onSubmit { app.rename(r, to: draft); editing = nil }
                            Button(tr("Saqlash", "Save")) { app.rename(r, to: draft); editing = nil }
                        } else {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.name).font(.body.weight(.medium))
                                Text("\(r.user)@\(r.host)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if r.id != app.current?.id {
                            Button(tr("O'tish", "Switch")) { Task { await app.switchTo(r) } }
                        } else {
                            Chip(text: tr("Hozirgi", "Current"), color: .green)
                        }
                        Button { draft = r.name; editing = r.id } label: { Image(systemName: "pencil") }
                            .buttonStyle(.borderless).help(tr("Nomini o'zgartirish", "Rename"))
                        Button { removing = r } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).foregroundStyle(.red).help(tr("O'chirish", "Remove"))
                    }
                }
            }
        }
        .confirmationDialog(tr("Router ro'yxatdan o'chirilsinmi?", "Remove this router from the list?"),
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            presenting: removing) { r in
            Button(tr("O'chirish", "Remove"), role: .destructive) { Task { await app.removeRouter(r) } }
        } message: { r in
            Text(tr("\(r.name): saqlangan parol Keychain'dan o'chiriladi. Routerning o'zida hech narsa o'zgarmaydi.",
                    "\(r.name): its saved password is removed from Keychain. Nothing changes on the router itself."))
        }
    }
}

struct LanguagePicker: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        Picker("", selection: $app.language) {
            Text("O'zbekcha").tag("uz")
            Text("English").tag("en")
        }
        .pickerStyle(.segmented).labelsHidden()
    }
}

// MARK: - Bo'limlar

enum Section: String, CaseIterable, Identifiable {
    case status, devices, wifi, guest, blocked, system
    var id: String { rawValue }
    var title: String {
        switch self {
        case .status: return tr("Holat", "Status")
        case .devices: return tr("Qurilmalar", "Devices")
        case .wifi: return "Wi-Fi"
        case .guest: return tr("Mehmon Wi-Fi", "Guest Wi-Fi")
        case .blocked: return tr("Bloklanganlar", "Blocked")
        case .system: return tr("Tizim", "System")
        }
    }
    var icon: String {
        switch self {
        case .status: return "gauge.with.dots.needle.67percent"
        case .devices: return "laptopcomputer.and.iphone"
        case .wifi: return "wifi"
        case .guest: return "person.2.fill"
        case .blocked: return "hand.raised.fill"
        case .system: return "gearshape.fill"
        }
    }
    /// Brend gradienti: har bo'limning o'z rangi.
    var gradient: [Color] {
        switch self {
        case .status: return Brand.blue
        case .devices: return Brand.green
        case .wifi: return Brand.blue
        case .guest: return Brand.orange
        case .blocked: return Brand.pink
        case .system: return [Color(white: 0.55), Color(white: 0.4)]
        }
    }
    var color: Color {
        switch self {
        case .status: return .blue
        case .devices: return .indigo
        case .wifi: return Color(red: 0.0, green: 0.48, blue: 1.0)
        case .guest: return .green
        case .blocked: return .red
        case .system: return .gray
        }
    }
}

struct MainView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $app.section) { s in
                HStack(spacing: 10) {
                    IconTile(symbol: s.icon, color: s.color, size: 24, colors: s.gradient)
                    Text(s.title).foregroundStyle(Ink.primary)
                    Spacer()
                    if let n = badge(s) { Text("\(n)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                }
                .padding(.vertical, 2)
                .tag(s)
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 230)
            .safeAreaInset(edge: .top) { RouterSwitcher() }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    PulseDot(color: app.wan.connected ? .green : .red)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.lastUpdate == nil ? tr("Yuklanmoqda…", "Loading…") : (app.wan.connected ? tr("Internet bor", "Online") : tr("Internet yo'q", "Offline")))
                            .font(.caption.weight(.semibold))
                        if let t = app.lastUpdate {
                            Text(tr("Yangilandi ", "Updated ") + t.formatted(date: .omitted, time: .standard)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(12)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(10)
            }
        } detail: {
            Group {
                switch app.section ?? .status {
                case .status: StatusView()
                case .devices: DevicesView()
                case .wifi: WifiView(guest: false)
                case .guest: WifiView(guest: true)
                case .blocked: BlockedView()
                case .system: SystemView()
                }
            }
            .id(app.section ?? .status)
            .appearIn()
            .frame(minWidth: 620, maxWidth: .infinity, minHeight: 520, maxHeight: .infinity)
            .background(Ink.page)
            .foregroundStyle(Ink.primary)
            .tint(Brand.blue[0])
            .toolbar {
                if app.busy { ToolbarItem { ProgressView().controlSize(.small) } }
                ToolbarItem {
                    Button { Task { await app.refreshAll() } } label: { Label(tr("Yangilash", "Refresh"), systemImage: "arrow.clockwise") }
                        .keyboardShortcut("r")
                }
            }
        }
        .sheet(isPresented: Binding(get: { app.addingRouter }, set: { if !$0 { app.cancelAddRouter() } })) {
            AddRouterSheet().environmentObject(app)
        }
        .alert(tr("Xatolik", "Error"), isPresented: Binding(get: { app.error != nil }, set: { if !$0 { app.error = nil } })) {
            Button("OK") { app.error = nil }
        } message: { Text(app.error ?? "") }
        .alert(tr("Bajarildi", "Done"), isPresented: Binding(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } })) {
            Button("OK") { app.notice = nil }
        } message: { Text(app.notice ?? "") }
    }

    func badge(_ s: Section) -> Int? {
        switch s {
        case .devices: return app.devices.filter(\.online).count
        case .guest: let n = app.wlans.filter { !$0.isPrimary }.count; return n > 0 ? n : nil
        case .blocked: let n = app.wifiBlocked.count + app.lanBlocked.count; return n > 0 ? n : nil
        default: return nil
        }
    }
}

// MARK: - Holat

struct StatusView: View {
    @EnvironmentObject var app: AppState
    @LocalState private var showUptime = false
    @LocalState private var showSignal = false

    var online: Int { app.devices.filter(\.online).count }
    var rxColor: Color {
        switch app.optic.rxLevel {
        case 1, 2: return .green
        case 4: return .red
        default: return .orange
        }
    }

    /// Yaxlitlangan signal: "−25.0"
    var rxShort: String { app.optic.rxValue.map { String(format: "%.1f", $0).replacingOccurrences(of: "-", with: "−") } ?? "—" }
    /// Taqqoslash: hozir va kuzatuv boshidagi qurilmalar soni.
    var deviceTrend: String? {
        guard let first = app.history.first, app.history.count > 2 else { return nil }
        let d = online - first.online
        let mins = Int(Date().timeIntervalSince(first.time) / 60)
        let when = mins < 60 ? tr("\(mins) daqiqa oldin", "\(mins) min ago") : tr("\(mins / 60) soat oldin", "\(mins / 60) h ago")
        if d == 0 { return tr("o'zgarmadi · ", "no change · ") + when }
        return (d > 0 ? "↑ \(d)" : "↓ \(-d)") + tr(" · ", " vs ") + when
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                hero
                HStack(alignment: .top, spacing: Space.m) {
                    metricTile(title: tr("Optik signal", "Optical signal"), value: rxShort, unit: "dBm",
                               note: tr("\(app.optic.rxQuality) · norma −8…−27", "\(app.optic.rxQuality) · normal −8…−27"),
                               colors: app.optic.rxLevel == 4 ? Brand.pink : (app.optic.rxLevel == 3 ? Brand.orange : Brand.green),
                               glyph: .triangle) { showSignal = true }
                        .popover(isPresented: $showSignal, arrowEdge: .bottom) { signalPopover }
                    metricTile(title: tr("Harorat", "Temperature"), value: app.optic.temperature.isEmpty ? "—" : "\(app.optic.temperature)°", unit: "C",
                               note: tr("optik modul · norma 70° gacha", "optical module · normal up to 70°"),
                               colors: (Double(app.optic.temperature) ?? 0) > 70 ? Brand.pink : Brand.orange,
                               glyph: .diamond) { showSignal = true }
                }
                .appearIn(0.08)
                Card {
                    VStack(alignment: .leading, spacing: Space.s) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(tr("Hozir nechta qurilma onlayn?", "How many devices are online?")).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(Ink.primary)
                            Spacer()
                            Text(tr("har 20 soniyada", "every 20 seconds")).font(.caption).foregroundStyle(Ink.tertiary)
                        }
                        if app.history.count < 2 {
                            Text(tr("Grafik bir daqiqada paydo bo'ladi — ilova har 20 soniyada routerdan o'qiydi.", "The chart appears within a minute — the app reads the router every 20 seconds."))
                                .foregroundStyle(Ink.secondary).frame(maxWidth: .infinity, minHeight: 120)
                        } else {
                            let last = app.history.last!
                            Chart {
                                ForEach(app.history) { s in
                                    AreaMark(x: .value("t", s.time), y: .value("n", s.online))
                                        .foregroundStyle(LinearGradient(colors: [Brand.blue[0].opacity(0.18), Brand.blue[0].opacity(0.0)], startPoint: .top, endPoint: .bottom))
                                        .interpolationMethod(.catmullRom)
                                    LineMark(x: .value("t", s.time), y: .value("n", s.online))
                                        .foregroundStyle(Color.gray.opacity(0.55))
                                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                                        .interpolationMethod(.catmullRom)
                                }
                                // Bitta urg'u: oxirgi nuqta va uning yorlig'i (legend o'rniga)
                                PointMark(x: .value("t", last.time), y: .value("n", last.online))
                                    .foregroundStyle(Brand.blue[0]).symbolSize(70)
                                    .annotation(position: .topLeading, spacing: 4) {
                                        Text(tr("\(last.online) hozir", "\(last.online) now")).font(.caption.weight(.bold)).foregroundStyle(Brand.blue[0])
                                    }
                            }
                            .chartYScale(domain: 0...max(5, (app.history.map(\.online).max() ?? 0) + 2))
                            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in AxisGridLine().foregroundStyle(Ink.line); AxisValueLabel() } }
                            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.hour().minute()) } }
                            .frame(height: 140)
                        }
                    }
                }
                GroupTitle(text: tr("Tafsilotlar", "Details"))
                HStack(alignment: .top, spacing: Space.m) {
                    infoCard(tr("Internet ulanishi", "Internet connection"), "globe", Brand.blue, internetRows)
                    infoCard(tr("Optik liniya", "Optical line"), "light.beacon.max.fill", Brand.orange, opticRows)
                }
                infoCard("Router", "wifi.router.fill", [Color.gray.opacity(0.8), Color.gray], [
                    (tr("Model", "Model"), app.info.model), (tr("Dasturiy ta'minot", "Firmware"), app.info.software),
                    (tr("Apparat", "Hardware"), app.info.hardware), (tr("Seriya raqami", "Serial number"), app.info.serial),
                ])
            }
            .padding(Space.l)
        }
    }

    /// Kichik ko'rsatkich kartasi: geometrik belgi, yaxlitlangan raqam, me'yor bilan taqqoslash.
    func metricTile(title: String, value: String, unit: String, note: String, colors: [Color], glyph: GlyphShape.Kind, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.gradient(colors))
                    .frame(width: 52, height: 52)
                    .overlay(GlyphShape(kind: glyph, color: .white, size: 20))
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(title).font(.callout).foregroundStyle(Ink.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(value).font(Brand.display(28)).foregroundStyle(Ink.primary).monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(.snappy, value: value)
                        Text(unit).font(.callout.weight(.semibold)).foregroundStyle(Ink.tertiary)
                    }
                    Text(note).font(.caption).foregroundStyle(Ink.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.surface))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverLift()
        .help(tr("Batafsil", "Details"))
    }

    var internetRows: [(String, String)] {
        var r: [(String, String)] = [(tr("Ulanish", "Connection"), app.wan.name), (tr("Tashqi IP", "Public IP"), app.wan.ip), (tr("Shlyuz", "Gateway"), app.wan.gateway)]
        if app.wan.uptimeSeconds > 0 { r.append((tr("Uzluksiz ishlamoqda", "Up for"), formatDuration(app.wan.uptimeSeconds))) }
        return r
    }
    var opticRows: [(String, String)] {
        [(tr("Holat", "Status"), app.optic.linkStatus),
         (tr("Qabul (RX)", "Receive (RX)"), app.optic.rxPower.isEmpty ? "" : "\(app.optic.rxPower) dBm"),
         (tr("Uzatish (TX)", "Transmit (TX)"), app.optic.txPower.isEmpty ? "" : "\(app.optic.txPower) dBm"),
         (tr("Kuchlanish", "Voltage"), app.optic.voltage.isEmpty ? "" : "\(app.optic.voltage) mV")]
    }

    /// Banner rangi internet holatini bildiradi: yashil — bor, qizil — yo'q, kulrang — yuklanmoqda.
    var heroColors: [Color] {
        if app.lastUpdate == nil { return Brand.ink }
        return app.wan.connected
            ? [Color(red: 0.04, green: 0.42, blue: 0.30), Color(red: 0.02, green: 0.26, blue: 0.24)]
            : [Color(red: 0.62, green: 0.12, blue: 0.18), Color(red: 0.36, green: 0.06, blue: 0.12)]
    }

    var hero: some View {
        let loading = app.lastUpdate == nil
        let ok = app.wan.connected
        let title = loading ? tr("Yuklanmoqda…", "Loading…") : (ok ? tr("Internet bor", "Internet is on") : tr("Internet yo'q", "Internet is off"))
        let detail: String = loading ? "" : (ok
            ? (app.wan.uptimeSeconds > 0 ? tr("\(formatDuration(app.wan.uptimeSeconds)) uzilmasdan ishlayapti", "Running without a drop for \(formatDuration(app.wan.uptimeSeconds))") : "")
            : tr("Router provayderga ulana olmayapti", "The router can't reach your provider"))
        return HStack(alignment: .center, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.s) {
                Image(systemName: loading ? "hourglass" : (ok ? "checkmark.circle.fill" : "xmark.octagon.fill"))
                    .font(.system(size: 30, weight: .bold)).foregroundStyle(.white.opacity(0.9))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: ok)
                Text(title).font(Brand.display(44)).foregroundStyle(.white)
                    .contentTransition(.interpolate)
                if !loading {
                    HStack(spacing: Space.s) {
                        Button { app.section = .devices } label: {
                            Text(tr("\(online) ta qurilma ulangan", "\(online) devices connected"))
                                .font(.body.weight(.bold)).foregroundStyle(.white)
                                .contentTransition(.numericText())
                                .animation(.snappy, value: online)
                        }
                        .buttonStyle(.plain)
                        .help(tr("Qurilmalar ro'yxatini ochish", "Open the device list"))
                        if !detail.isEmpty {
                            Text("·").foregroundStyle(.white.opacity(0.5))
                            Button { if ok { showUptime = true } } label: {
                                Text(detail).font(.body.weight(.medium)).foregroundStyle(.white.opacity(0.75))
                            }
                            .buttonStyle(.plain)
                            .help(ok ? tr("Qachondan beri ulanganini ko'rish", "See since when it's connected") : "")
                            .popover(isPresented: $showUptime, arrowEdge: .bottom) { uptimePopover }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            // Yaltiroq geometrik bezaklar
            ZStack {
                GlossyBlob(colors: ok || loading ? Brand.blue : Brand.orange, size: 96).floating(7, duration: 3.2).offset(x: 10, y: -6)
                GlossyBlob(colors: ok || loading ? Brand.green : Brand.pink, size: 40).floating(5, duration: 2.4).offset(x: -66, y: 48)
                GlyphShape(kind: .triangle, color: Brand.orange[1], size: 24).rotationEffect(.degrees(-12)).floating(4, duration: 2.8).offset(x: 68, y: 54)
            }
            .frame(width: 180, height: 140)
            .allowsHitTesting(false)
        }
        .padding(Space.l)
        .background(Brand.gradient(heroColors))
        .animation(.easeInOut(duration: 0.4), value: ok)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.08)))
    }

    var uptimePopover: some View {
        let since = Date().addingTimeInterval(-Double(app.wan.uptimeSeconds))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconTile(symbol: "clock.fill", color: .blue, size: 32)
                Text(tr("Internet ulanish vaqti", "Internet uptime")).font(.headline)
            }
            Text(tr("Router provayderga oxirgi marta \(shortDateTime(since)) da ulangan va shundan beri internet bir marta ham uzilmagan — \(formatDuration(app.wan.uptimeSeconds)).",
                    "The router last connected to your provider \(shortDateTime(since)) and the internet has not dropped since — \(formatDuration(app.wan.uptimeSeconds))."))
                .fixedSize(horizontal: false, vertical: true)
            Text(tr("Router qayta yuklansa yoki liniya uzilsa, hisob noldan boshlanadi.", "The counter restarts if the router reboots or the line drops."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(internetRows, id: \.0) { k, v in
                    GridRow { Text(k).foregroundStyle(.secondary); Text(v.isEmpty ? "—" : v).textSelection(.enabled) }
                }
            }
        }
        .padding(18).frame(width: 340)
    }

    var signalPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconTile(symbol: "light.beacon.max.fill", color: rxColor, size: 32)
                Text(tr("Optik signal", "Optical signal")).font(.headline)
            }
            Text(tr("Provayderdan kelayotgan optik tolaning signal kuchi. Odatiy diapazon −8 … −27 dBm; −25 dan yuqori bo'lsa yaxshi.",
                    "Strength of the fibre signal from your provider. Normal range is −8 … −27 dBm; above −25 is good."))
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(opticRows + [(tr("Harorat", "Temperature"), app.optic.temperature.isEmpty ? "" : "\(app.optic.temperature) °C")], id: \.0) { k, v in
                    GridRow { Text(k).foregroundStyle(.secondary); Text(v.isEmpty ? "—" : v) }
                }
            }
        }
        .padding(18).frame(width: 340)
    }

    func heroChip(_ icon: String, _ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Label(text, systemImage: icon)
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).opacity(0.7)
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .foregroundStyle(.white)
            .background(.white.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
    }

    /// -30 dBm (0) ... -8 dBm (1) oralig'ida.
    var rxFraction: Double {
        guard let v = app.optic.rxValue else { return 0 }
        return (v + 30) / 22
    }
    var tempFraction: Double { (Double(app.optic.temperature) ?? 0) / 85 }
    var tempColor: Color { (Double(app.optic.temperature) ?? 0) > 70 ? .red : .teal }
    var wifiShare: Double {
        let on = app.devices.filter(\.online)
        return on.isEmpty ? 0 : Double(on.filter(\.isWifi).count) / Double(on.count)
    }

    func infoCard(_ title: String, _ icon: String, _ colors: [Color], _ rows: [(String, String)]) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.s) {
                    IconTile(symbol: icon, color: colors[0], size: 28, colors: colors)
                    Text(title).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(Ink.primary)
                }
                Grid(alignment: .leading, horizontalSpacing: Space.l, verticalSpacing: Space.s) {
                    ForEach(rows, id: \.0) { k, v in
                        GridRow {
                            Text(k).foregroundStyle(Ink.secondary)
                            Text(v.isEmpty ? "—" : v).textSelection(.enabled).fontWeight(.medium).foregroundStyle(Ink.primary)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Qurilmalar

struct DevicesView: View {
    @EnvironmentObject var app: AppState
    @LocalState private var showOffline = true
    @LocalState private var search = ""
    @LocalState private var confirm: ConnectedDevice?
    @LocalState private var selecting = false
    @LocalState private var selected: Set<String> = []
    @LocalState private var confirmMany = false
    @LocalState private var renaming: ConnectedDevice?
    @LocalState private var newName = ""

    var shown: [ConnectedDevice] {
        app.devices.filter { (showOffline || $0.online) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.routerName.localizedCaseInsensitiveContains(search) || $0.ip.contains(search) || $0.mac.contains(search.lowercased())) }
    }
    /// Bloklash mumkin bo'lganlar: shu Mac emas va hali bloklanmagan.
    func blockable(_ d: ConnectedDevice) -> Bool { app.isBlocked(d) == nil && !RouterClient.localIPv4s().contains(d.ip) }
    var selectedDevices: [ConnectedDevice] { app.devices.filter { selected.contains($0.mac) && blockable($0) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .center) {
                    SectionHeader(title: tr("Qurilmalar", "Devices"), symbol: "laptopcomputer.and.iphone", color: .indigo,
                                  subtitle: tr("\(app.devices.filter(\.online).count) ta onlayn, jami \(app.devices.count) ta",
                                               "\(app.devices.filter(\.online).count) online, \(app.devices.count) total"),
                                  colors: Section.devices.gradient)
                    Spacer()
                    Button {
                        selecting.toggle()
                        if !selecting { selected = [] }
                    } label: {
                        Label(selecting ? tr("Tayyor", "Done") : tr("Tanlash", "Select"), systemImage: selecting ? "checkmark.circle.fill" : "checklist")
                    }
                    .controlSize(.large)
                }
                HStack(spacing: Space.m) {
                    HStack(spacing: Space.s) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Ink.tertiary)
                        TextField(tr("Nomi, IP yoki MAC bo'yicha qidirish", "Search by name, IP or MAC"), text: $search).textFieldStyle(.plain)
                        if !search.isEmpty {
                            Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.tertiary) }
                                .buttonStyle(.plain).help(tr("Qidiruvni tozalash", "Clear search"))
                        }
                    }
                    .padding(.horizontal, Space.m - 4).padding(.vertical, Space.s)
                    .background(Ink.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ink.line))
                    // Darhol ishlaydigan filtr — shuning uchun switch
                    Toggle(tr("Oflaynlarni ko'rsatish", "Show offline"), isOn: $showOffline).toggleStyle(.switch)
                }
                let list = shown
                let fav = list.filter { app.isFavorite($0) }
                let rest = list.filter { !app.isFavorite($0) }
                let on = rest.filter(\.online), off = rest.filter { !$0.online }
                if !fav.isEmpty {
                    GroupTitle(text: tr("Saralanganlar", "Favorites"), trailing: "\(fav.count)")
                    Card(padding: Space.xs) { VStack(spacing: 0) { ForEach(fav) { deviceRow($0) } } }
                }
                if !on.isEmpty {
                    GroupTitle(text: tr("Onlayn", "Online"), trailing: "\(on.count)")
                    Card(padding: Space.xs) { VStack(spacing: 0) { ForEach(on) { deviceRow($0) } } }
                }
                if !off.isEmpty {
                    GroupTitle(text: tr("Oflayn", "Offline"), trailing: "\(off.count)")
                    Card(padding: Space.xs) { VStack(spacing: 0) { ForEach(off) { deviceRow($0) } } }
                }
                if list.isEmpty {
                    EmptyCard(symbol: "magnifyingglass", title: tr("Hech narsa topilmadi", "Nothing found"),
                              text: tr("\"\(search)\" nomli, IP yoki MAC manzilli qurilma yo'q. Qidiruvni qisqartiring yoki oflaynlarni ham ko'rsating.",
                                       "No device matches \"\(search)\". Try a shorter search or show offline devices."),
                              actionTitle: tr("Qidiruvni tozalash", "Clear search")) { search = ""; showOffline = true }
                }
                Text(tr("☆ — qurilmani Saralanganlarga qo'shadi, ✎ — nomini o'zgartiradi (nom routerda saqlanadi). \"Oxirgi\" vaqtni ilova o'zi eslab qoladi, ≈ — router ma'lumotidan taxmin.",
                        "☆ adds a device to Favorites, ✎ renames it (the name is saved on the router). \"Last seen\" is remembered by this app, ≈ means estimated from router data."))
                    .font(.caption).foregroundStyle(Ink.tertiary).padding(.top, Space.s)
            }
            .padding(Space.l)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: app.favorites)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: showOffline)
        }
        .safeAreaInset(edge: .bottom) {
            if selecting { selectionBar }
        }
        .alert(tr("Qurilma nomi", "Device name"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { d in
            TextField(d.originalName, text: $newName)
            Button(tr("Saqlash", "Save")) { let n = newName; renaming = nil; Task { await app.rename(d, to: n) } }.keyboardShortcut(.defaultAction)
            if d.isRenamed {
                Button(tr("Asl nomini qaytarish", "Restore original name")) { renaming = nil; Task { await app.rename(d, to: "") } }
            }
            Button(tr("Bekor qilish", "Cancel"), role: .cancel) { renaming = nil }
        } message: { d in
            Text(tr("Asl nomi: \(d.originalName). Yangi nom routerning o'zida saqlanadi — router saytida va do'stingizning ilovasida ham ko'rinadi.",
                    "Original name: \(d.originalName). The new name is saved on the router itself, so it also shows on the router's website and in other apps."))
        }
        .confirmationDialog(tr("Qurilmani bloklash", "Block device"), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), presenting: confirm) { d in
            Button(tr("\(d.name) ni bloklash", "Block \(d.name)"), role: .destructive) {
                Task { await app.perform(tr("\(d.name) bloklandi.", "\(d.name) blocked.")) { try await $0.block(d) } }
            }
        } message: { d in
            Text(tr("\(d.name) (\(d.mac.uppercased())) routerga ulana olmaydi. Keyin \"Bloklanganlar\" bo'limidan ochish mumkin.",
                    "\(d.name) (\(d.mac.uppercased())) won't be able to connect. You can unblock it later in \"Blocked\"."))
        }
        .confirmationDialog(tr("\(selectedDevices.count) ta qurilmani bloklash", "Block \(selectedDevices.count) devices"), isPresented: $confirmMany) {
            Button(tr("Hammasini bloklash", "Block all"), role: .destructive) {
                let list = selectedDevices
                selecting = false; selected = []
                Task { await app.blockMany(list) }
            }
        } message: {
            Text(selectedDevices.map(\.name).joined(separator: ", "))
        }
    }

    var selectionBar: some View {
        let candidates = shown.filter(blockable)
        let allOn = !candidates.isEmpty && candidates.allSatisfy { selected.contains($0.mac) }
        return HStack(spacing: 12) {
            Button(allOn ? tr("Tanlovni bekor qilish", "Deselect all") : tr("Hammasini tanlash", "Select all")) {
                if allOn { selected = [] } else { selected = Set(candidates.map(\.mac)) }
            }
            Text(tr("\(selectedDevices.count) ta tanlandi", "\(selectedDevices.count) selected")).foregroundStyle(.secondary)
            Spacer()
            Button(role: .destructive) { confirmMany = true } label: {
                Label(tr("Tanlanganlarni bloklash", "Block selected"), systemImage: "hand.raised.fill")
            }
            .buttonStyle(.borderedProminent).tint(.red)
            .disabled(selectedDevices.isEmpty || app.busy)
        }
        .padding(14)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    func timeLine(_ d: ConnectedDevice) -> String {
        if d.online {
            if let s = parseHourMinute(d.connectedTime) {
                let since = Date().addingTimeInterval(-Double(s))
                return tr("Ulangan: \(shortDateTime(since))", "Connected: \(shortDateTime(since))")
            }
            return tr("Hozir onlayn", "Online now")
        }
        guard let ls = app.lastSeenInfo(d) else { return tr("Oxirgi: noma'lum", "Last seen: unknown") }
        let mark = ls.estimated ? "≈ " : ""
        return tr("Oxirgi: ", "Last seen: ") + mark + shortDateTime(ls.date) + " · " + relativeTime(ls.date)
    }

    func deviceRow(_ d: ConnectedDevice) -> some View {
        let kind = d.kind
        let blocked = app.isBlocked(d)
        let isSelf = RouterClient.localIPv4s().contains(d.ip)
        let canPick = selecting && blockable(d)
        let picked = selected.contains(d.mac)
        return ListRow {
            HStack(spacing: Space.m - 4) {
                if selecting {
                    // Tanlov keyin "Bloklash" tugmasi bilan tasdiqlanadi — shuning uchun checkbox
                    Image(systemName: picked ? "checkmark.square.fill" : "square")
                        .font(.system(size: 18))
                        .foregroundStyle(picked ? Brand.pink[0] : Ink.tertiary)
                        .opacity(canPick ? 1 : 0.3)
                }
                ZStack(alignment: .bottomTrailing) {
                    IconTile(symbol: kind.icon, color: d.online ? kind.color : .gray, size: 36)
                        .saturation(d.online ? 1 : 0).opacity(d.online ? 1 : 0.7)
                    Circle().fill(blocked != nil ? Brand.pink[0] : (d.online ? Brand.green[0] : Color.gray))
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(Ink.surface, lineWidth: 2))
                        .offset(x: 3, y: 3)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Space.s - 2) {
                        Text(d.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.primary).lineLimit(1)
                        if isSelf { Chip(text: tr("shu Mac", "this Mac"), color: .blue) }
                        if blocked != nil { Chip(text: tr("bloklangan", "blocked"), color: .red, symbol: "hand.raised.fill") }
                    }
                    Text(([d.isRenamed ? d.originalName : nil, d.ip, portLabel(d)] as [String?]).compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Ink.secondary).lineLimit(1)
                }
                .frame(minWidth: 180, alignment: .leading)
                Spacer(minLength: Space.s)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(timeLine(d)).font(.caption).foregroundStyle(d.online ? Ink.secondary : Ink.tertiary).lineLimit(1)
                    Text(d.mac.uppercased()).font(.system(.caption2, design: .monospaced)).foregroundStyle(Ink.tertiary)
                }
                if !selecting {
                    HStack(spacing: Space.xs) {
                        Button { app.toggleFavorite(d) } label: {
                            Image(systemName: app.isFavorite(d) ? "star.fill" : "star")
                                .foregroundStyle(app.isFavorite(d) ? Brand.orange[1] : Ink.tertiary)
                                .contentTransition(.symbolEffect(.replace))
                                .symbolEffect(.bounce, value: app.isFavorite(d))
                        }
                        .buttonStyle(.borderless)
                        .help(app.isFavorite(d) ? tr("Saralanganlardan olib tashlash", "Remove from Favorites") : tr("Saralanganlarga qo'shish", "Add to Favorites"))
                        Button { newName = d.name; renaming = d } label: {
                            Image(systemName: "pencil").foregroundStyle(Ink.tertiary)
                        }
                        .buttonStyle(.borderless)
                        .help(tr("Nomini o'zgartirish", "Rename"))
                    }
                    Group {
                        if let e = blocked {
                            Button(tr("Ochish", "Unblock")) { Task { await app.perform(tr("\(d.name) qayta ulandi.", "\(d.name) unblocked.")) { try await $0.unblock(e) } } }
                        } else if !isSelf {
                            Button { confirm = d } label: { Label(tr("Bloklash", "Block"), systemImage: "hand.raised") }
                        }
                    }
                    .controlSize(.small)
                    .frame(minWidth: 84, alignment: .trailing)
                }
            }
        }
        .contextMenu {
            Button(app.isFavorite(d) ? tr("Saralanganlardan olib tashlash", "Remove from Favorites") : tr("Saralanganlarga qo'shish", "Add to Favorites")) { app.toggleFavorite(d) }
            Button(tr("Nomini o'zgartirish…", "Rename…")) { newName = d.name; renaming = d }
        }
        .onTapGesture {
            guard canPick else { return }
            if picked { selected.remove(d.mac) } else { selected.insert(d.mac) }
        }
    }

    func portLabel(_ d: ConnectedDevice) -> String {
        if let inst = d.ssidInstance, let w = app.wlans.first(where: { $0.instance == inst }) { return "\(w.band) · \(w.ssid)" }
        return d.port == "--" ? tr("kabel", "cable") : d.port
    }
}

// MARK: - Wi-Fi

struct WifiView: View {
    @EnvironmentObject var app: AppState
    let guest: Bool
    @LocalState private var showCreate = false

    var nets: [WlanNetwork] { app.wlans.filter { guest ? !$0.isPrimary : $0.isPrimary } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack {
                    SectionHeader(title: guest ? tr("Mehmon Wi-Fi", "Guest Wi-Fi") : "Wi-Fi",
                                  symbol: guest ? "person.2.fill" : "wifi",
                                  color: guest ? .green : Color(red: 0, green: 0.48, blue: 1),
                                  subtitle: guest ? tr("Mehmonlar uchun alohida tarmoq", "A separate network for guests") : tr("Uy tarmoqlaringiz", "Your home networks"),
                                  colors: guest ? Section.guest.gradient : Section.wifi.gradient)
                    Spacer()
                    if guest {
                        Button { showCreate = true } label: { Label(tr("Mehmon tarmog'i yaratish", "Create guest network"), systemImage: "plus") }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                    }
                }
                if guest {
                    Card {
                        HStack(alignment: .top, spacing: Space.m - 4) {
                            IconTile(symbol: "info", color: .green, size: 28, colors: Brand.orange)
                            Text(tr("Mehmonlar o'z nomi va paroli bo'lgan alohida tarmoqqa ulanadi. Ulanishlar sonini cheklash mumkin, QR kodni ko'rsatsangiz, telefon kamerasi bilan bir zumda ulanishadi. Tezlikni cheklashni router qo'llab-quvvatlamaydi.", "Guests join a separate network with its own name and password. You can limit the number of connections, and guests can join instantly by scanning the QR code. The router does not support speed limits."))
                                .foregroundStyle(Ink.secondary).lineSpacing(4)
                        }
                    }
                    if nets.isEmpty {
                        EmptyCard(symbol: "person.2.wave.2", title: tr("Mehmonlar hali uy tarmog'ingizga ulanadi", "Guests still join your home network"),
                                  text: tr("Alohida tarmoq yarating: mehmonlar QR kodni skanerlab ulanadi, uy parolingiz esa sir qoladi. Nomi va paroli tayyorlab beriladi.",
                                           "Create a separate network: guests join by scanning a QR code and your home password stays private. The name and password are filled in for you."),
                                  actionTitle: tr("Mehmon tarmog'i yaratish", "Create guest network")) { showCreate = true }
                    }
                }
                ForEach(nets) { w in WlanEditor(network: w, colors: guest ? Brand.orange : (w.band.hasPrefix("5") ? Brand.green : Brand.blue)) }
                if !guest {
                    GroupTitle(text: tr("Kengaytirilgan sozlamalar", "Advanced settings"), trailing: tr("kanal, kenglik, signal kuchi", "channel, width, power"))
                    ForEach(app.radios) { r in RadioEditor(radio: r) }
                    RouterSiteCard(text: tr("WPS, Wi-Fi jadvali (vaqt bo'yicha o'chirish), qo'shimcha xavfsizlik va boshqa sozlamalar router saytida: Advance → WLAN bo'limi.",
                                            "WPS, Wi-Fi schedule, extra security and other options are on the router website: Advance → WLAN."))
                }
            }
            .padding(Space.l)
        }
        .sheet(isPresented: $showCreate) { GuestCreateSheet() }
    }
}

struct WlanEditor: View {
    @EnvironmentObject var app: AppState
    let network: WlanNetwork
    let colors: [Color]
    var accent: Color { colors[0] }
    @LocalState private var draft: WlanNetwork
    @LocalState private var reveal = false
    @LocalState private var confirmDelete = false

    init(network: WlanNetwork, colors: [Color]) {
        self.network = network
        self.colors = colors
        _draft = LocalState(wrappedValue: network)
    }

    var valid: Bool { !draft.ssid.trimmingCharacters(in: .whitespaces).isEmpty && draft.ssid.count <= 32 && (8...63).contains(draft.password.count) }
    var clients: Int { app.devices.filter { $0.online && $0.ssidInstance == network.instance }.count }

    var body: some View {
        VStack(spacing: 0) {
            // Gradient sarlavha (holat almashtirgichsiz: o'zgarishlar "Saqlash" bilan kuchga kiradi)
            HStack(spacing: Space.m) {
                Image(systemName: draft.enabled ? "wifi" : "wifi.slash")
                    .font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 52, height: 52).background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(network.ssid).font(Brand.display(22)).foregroundStyle(.white)
                    HStack(spacing: Space.s - 2) {
                        whiteChip(network.band)
                        whiteChip(tr("\(clients) ulangan", "\(clients) connected"))
                        whiteChip(network.enabled ? (network.advertised ? tr("ko'rinadi", "visible") : tr("yashirin", "hidden")) : tr("o'chiq", "off"))
                    }
                }
                Spacer()
                GlyphShape(kind: network.band.hasPrefix("5") ? .square : .circle, color: .white.opacity(0.25), size: 56)
            }
            .padding(Space.m + 2)
            .background(Brand.gradient(draft.enabled ? colors : [.gray.opacity(0.7), .gray]))

            HStack(alignment: .top, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.m - 4) {
                    row("textformat", tr("Tarmoq nomi", "Network name")) { TextField("SSID", text: $draft.ssid).textFieldStyle(.roundedBorder) }
                    row("key.fill", tr("Parol", "Password")) {
                        HStack {
                            if reveal { TextField(tr("Parol", "Password"), text: $draft.password).textFieldStyle(.roundedBorder) }
                            else { SecureField(tr("Parol", "Password"), text: $draft.password).textFieldStyle(.roundedBorder) }
                            Button { reveal.toggle() } label: { Image(systemName: reveal ? "eye.slash" : "eye") }.buttonStyle(.borderless)
                                .help(reveal ? tr("Parolni yashirish", "Hide password") : tr("Parolni ko'rsatish", "Show password"))
                        }
                    }
                    // Forma "Saqlash" bilan tasdiqlanadi — shuning uchun switch emas, checkbox
                    row("power", tr("Holati", "Status")) {
                        Toggle(tr("Tarmoq yoqilgan", "Network is on"), isOn: $draft.enabled).toggleStyle(.checkbox)
                    }
                    row("eye.fill", tr("Ko'rinishi", "Visibility")) {
                        Toggle(tr("Tarmoq ro'yxatida ko'rinsin", "Show in network lists"), isOn: $draft.advertised).toggleStyle(.checkbox)
                    }
                    row("person.3.fill", tr("Maks. ulanish", "Max. clients")) {
                        HStack {
                            Slider(value: Binding(get: { Double(draft.maxClients) }, set: { draft.maxClients = Int($0) }), in: 1...32, step: 1)
                            Text("\(draft.maxClients)").monospacedDigit().frame(width: 28)
                        }
                    }
                    if network.beaconType != "11i" {
                        Label(tr("Saqlanganda himoya WPA2-PSK (AES) ga o'tkaziladi.", "Security will be switched to WPA2-PSK (AES) on save."), systemImage: "exclamationmark.shield")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if draft.password.count > 0 && draft.password.count < 8 {
                        Label(tr("Parol kamida 8 belgi bo'lishi kerak.", "The password must be at least 8 characters."), systemImage: "xmark.circle").font(.caption).foregroundStyle(.red)
                    }
                }
                VStack(spacing: 6) {
                    QRCodeView(ssid: network.ssid, password: network.password, hidden: !network.advertised)
                    Label(tr("Kamera bilan ulanish", "Scan to join"), systemImage: "qrcode.viewfinder").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(Space.m + 2)

            HStack(spacing: Space.s) {
                if draft != network {
                    Label(tr("Saqlanmagan o'zgarishlar bor", "Unsaved changes"), systemImage: "circle.fill")
                        .font(.caption).foregroundStyle(Brand.orange[0])
                }
                if !network.isPrimary {
                    Button(role: .destructive) { confirmDelete = true } label: { Label(tr("O'chirib tashlash", "Delete"), systemImage: "trash") }
                }
                Spacer()
                Button(tr("Bekor qilish", "Cancel")) { draft = network }.disabled(draft == network)
                Button {
                    let d = draft
                    Task { await app.perform(tr("\(d.ssid) saqlandi. Bu tarmoqqa ulangan qurilmalar qayta ulanishi kerak bo'lishi mumkin.", "\(d.ssid) saved. Devices on this network may need to reconnect.")) { try await $0.saveWlan(d) } }
                } label: { Label(tr("Saqlash", "Save"), systemImage: "checkmark") }
                    .buttonStyle(.borderedProminent)
                    .disabled(draft == network || !valid || app.busy)
            }
            .padding(.horizontal, Space.m + 2).padding(.bottom, Space.m)
        }
        .background(Ink.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Ink.line))
        .onChange(of: network) { _, new in draft = new }
        .confirmationDialog(tr("\(network.ssid) tarmog'ini o'chirib tashlaysizmi?", "Delete the \(network.ssid) network?"), isPresented: $confirmDelete) {
            Button(tr("O'chirib tashlash", "Delete"), role: .destructive) {
                let n = network
                Task { await app.perform(tr("\(n.ssid) o'chirildi.", "\(n.ssid) deleted.")) { try await $0.deleteWlan(n) } }
            }
        }
    }

    func whiteChip(_ t: String) -> some View {
        Text(t).font(.caption.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 3).background(.white.opacity(0.22), in: Capsule())
    }

    @ViewBuilder func row<F: View>(_ icon: String, _ label: String, @ViewBuilder _ f: () -> F) -> some View {
        HStack(spacing: Space.m - 4) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(accent).frame(width: 20)
            Text(label).frame(width: 110, alignment: .leading).foregroundStyle(Ink.secondary)
            f()
        }
    }
}

struct GuestCreateSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @LocalState private var ssid = tr("Mehmonlar", "Guests")
    @LocalState private var password = GuestCreateSheet.randomPassword()
    @LocalState private var maxClients = 5
    @LocalState private var band5G = false

    static func randomPassword() -> String {
        let chars = Array("abcdefghjkmnpqrstuvwxyz23456789")
        return String((0..<10).map { _ in chars.randomElement()! })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                IconTile(symbol: "person.2.fill", color: .green, size: 40, colors: Brand.orange)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(tr("Yangi mehmon tarmog'i", "New guest network")).font(Brand.display(22))
                    Text(tr("QR kod orqali mehmonlar bir zumda ulanadi", "Guests join instantly with the QR code")).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .top, spacing: 18) {
                Form {
                    TextField(tr("Nomi", "Name"), text: $ssid)
                    HStack {
                        TextField(tr("Parol", "Password"), text: $password)
                        Button { password = Self.randomPassword() } label: { Image(systemName: "dice.fill") }.buttonStyle(.borderless).help(tr("Yangi parol", "New password"))
                    }
                    Stepper(tr("Maks. ulanish: \(maxClients)", "Max. clients: \(maxClients)"), value: $maxClients, in: 1...32)
                    Picker(tr("Diapazon", "Band"), selection: $band5G) {
                        Text("2.4 GHz").tag(false)
                        Text("5 GHz").tag(true)
                    }.pickerStyle(.segmented)
                }
                .formStyle(.grouped)
                QRCodeView(ssid: ssid, password: password, hidden: false).padding(.top, 12)
            }
            HStack {
                Spacer()
                Button(tr("Bekor qilish", "Cancel")) { dismiss() }
                Button {
                    let s = ssid, p = password, m = maxClients, b = band5G
                    dismiss()
                    Task { await app.perform(tr("\"\(s)\" mehmon tarmog'i yaratildi.", "Guest network \"\(s)\" created.")) { try await $0.createGuest(ssid: s, password: p, maxClients: m, band5G: b) } }
                } label: { Label(tr("Yaratish", "Create"), systemImage: "plus") }
                .buttonStyle(.borderedProminent)
                .disabled(ssid.isEmpty || password.count < 8)
            }
        }
        .padding(24).frame(width: 600)
    }
}

struct RadioEditor: View {
    @EnvironmentObject var app: AppState
    let radio: RadioSettings
    @LocalState private var draft: RadioSettings
    @LocalState private var confirm = false

    init(radio: RadioSettings) {
        self.radio = radio
        _draft = LocalState(wrappedValue: radio)
    }

    var accent: Color { radio.is5G ? Brand.green[0] : Brand.blue[0] }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    IconTile(symbol: radio.is5G ? "antenna.radiowaves.left.and.right" : "wifi", color: accent, size: 32, colors: radio.is5G ? Brand.green : Brand.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(radio.band).font(.system(size: 15, weight: .bold, design: .rounded))
                        Text(radio.is5G ? tr("Tezroq, lekin devorlardan yomonroq o'tadi", "Faster, but weaker through walls")
                                        : tr("Uzoqroqqa yetadi, kir mashina va kolonka shu yerda", "Longer range — washer and speaker use this"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    GridRow {
                        label("number", tr("Kanal", "Channel"))
                        Picker("", selection: $draft.channel) {
                            ForEach(radio.channelOptions, id: \.self) { c in Text(c == 0 ? tr("Avtomatik", "Automatic") : "\(c)").tag(c) }
                        }.labelsHidden().frame(maxWidth: 240)
                    }
                    GridRow {
                        label("arrow.left.and.right", tr("Kanal kengligi", "Channel width"))
                        Picker("", selection: $draft.width) {
                            ForEach(radio.widthOptions, id: \.0) { v, t in Text(t).tag(v) }
                        }.labelsHidden().frame(maxWidth: 240)
                    }
                    GridRow {
                        label("dot.radiowaves.right", tr("Signal kuchi", "Transmit power"))
                        Picker("", selection: $draft.power) {
                            ForEach([100, 80, 60, 40, 20], id: \.self) { p in Text("\(p)%").tag(p) }
                        }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 300)
                    }
                    GridRow {
                        label("cpu", tr("Standart", "Mode"))
                        Picker("", selection: $draft.mode) {
                            ForEach(radio.modeOptions, id: \.0) { v, t in Text(t).tag(v) }
                        }.labelsHidden().frame(maxWidth: 240)
                    }
                }
                HStack {
                    Label(tr("Saqlansa, bu diapazondagi Wi-Fi bir necha soniya uziladi.", "Saving restarts this band's Wi-Fi for a few seconds."),
                          systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(tr("Bekor qilish", "Cancel")) { draft = radio }.disabled(draft == radio)
                    Button { confirm = true } label: { Label(tr("Saqlash", "Save"), systemImage: "checkmark") }
                        .buttonStyle(.borderedProminent)
                        .disabled(draft == radio || app.busy)
                }
            }
        }
        .onChange(of: radio) { _, new in draft = new }
        .confirmationDialog(tr("\(radio.band) sozlamalari saqlansinmi?", "Save \(radio.band) settings?"), isPresented: $confirm) {
            Button(tr("Saqlash", "Save")) {
                let d = draft
                Task { await app.perform(tr("\(d.band) sozlamalari saqlandi.", "\(d.band) settings saved.")) { try await $0.saveRadio(d) } }
            }
        } message: {
            Text(tr("Shu diapazonga ulangan qurilmalar bir necha soniyaga uzilib, qayta ulanadi.", "Devices on this band will drop for a few seconds and reconnect."))
        }
    }

    func label(_ icon: String, _ text: String) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(accent).frame(width: 20)
            Text(text).foregroundStyle(Ink.secondary)
        }
    }
}

struct RouterSiteCard: View {
    @EnvironmentObject var app: AppState
    let text: String
    var body: some View {
        Card {
            HStack(spacing: 14) {
                IconTile(symbol: "safari.fill", color: .teal, size: 36, colors: Brand.green)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(tr("Router sayti", "Router website")).font(.system(size: 15, weight: .bold, design: .rounded))
                    Text(text).foregroundStyle(Ink.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    Text(app.routerURL.absoluteString).font(.caption.monospaced()).foregroundStyle(.tertiary).textSelection(.enabled)
                }
                Spacer()
                Button { app.openRouterSite() } label: { Label(tr("Ochish", "Open"), systemImage: "arrow.up.right.square") }
            }
        }
    }
}

// MARK: - Bloklanganlar

struct BlockedView: View {
    @EnvironmentObject var app: AppState
    /// Bir qurilma bir nechta SSID'da bloklangan bo'lishi mumkin — MAC bo'yicha bitta karta.
    var all: [MacFilterEntry] {
        var seen = Set<String>()
        return (app.wifiBlocked + app.lanBlocked).filter { seen.insert($0.mac + ($0.ssid == nil ? "L" : "W")).inserted }
    }
    func networks(_ e: MacFilterEntry) -> String {
        guard e.ssid != nil else { return tr("kabel", "cable") }
        let names = app.wifiBlocked.filter { $0.mac == e.mac }.compactMap { en -> String? in
            guard let n = en.ssid, let i = Int(n.filter(\.isNumber)) else { return en.ssid }
            return app.wlans.first { $0.instance == i }.map { "\($0.ssid) (\($0.band))" } ?? n
        }
        return names.joined(separator: ", ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader(title: tr("Bloklanganlar", "Blocked"), symbol: "hand.raised.fill", color: .red, subtitle: all.isEmpty ? tr("Hamma qurilmalar erkin ulanadi", "Every device can connect")
                                                    : tr("\(all.count) ta qurilma ulana olmaydi", "\(all.count) devices can't connect"),
                              colors: Section.blocked.gradient)
                if all.isEmpty {
                    EmptyCard(symbol: "checkmark.shield.fill", title: tr("Hech kim bloklanmagan", "Nobody is blocked"),
                              text: tr("Notanish qurilma ko'rsangiz, uni \"Qurilmalar\" bo'limida bloklang — u 2.4 va 5 GHz tarmoqlarga ulana olmay qoladi. Bloklanganlar shu yerda chiqadi.",
                                       "If you spot an unknown device, block it in \"Devices\" — it will be kept off both 2.4 and 5 GHz. Blocked devices show up here."),
                              color: Brand.green[0],
                              actionTitle: tr("Qurilmalarni ko'rish", "View devices")) { app.section = .devices }
                } else {
                    Card(padding: Space.xs) {
                        VStack(spacing: 0) {
                            ForEach(all) { e in
                                ListRow {
                                    HStack(spacing: Space.m - 4) {
                                        IconTile(symbol: e.ssid != nil ? "wifi.slash" : "cable.connector.slash", color: .red, size: 36, colors: Brand.pink)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(app.deviceName(forMac: e.mac)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.primary)
                                            Text(networks(e)).font(.caption).foregroundStyle(Ink.secondary)
                                        }
                                        Spacer()
                                        Text(e.mac.uppercased()).font(.system(.caption2, design: .monospaced)).foregroundStyle(Ink.tertiary)
                                        Button { Task { await app.perform(tr("Blokdan chiqarildi.", "Unblocked.")) { try await $0.unblock(e) } } }
                                            label: { Label(tr("Blokdan chiqarish", "Unblock"), systemImage: "lock.open") }
                                            .controlSize(.small)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(Space.l)
        }
    }
}

// MARK: - Tizim

struct SystemView: View {
    @EnvironmentObject var app: AppState
    @LocalState private var confirmReboot = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader(title: tr("Tizim", "System"), symbol: "gearshape.fill", color: .gray,
                              subtitle: [app.info.model, app.info.software].filter { !$0.isEmpty }.joined(separator: " · "),
                              colors: Section.system.gradient)
                RoutersCard()

                GroupTitle(text: tr("Ilova", "App"))
                Card(padding: Space.xs) {
                    VStack(spacing: 0) {
                        setting("globe", Brand.green, tr("Til", "Language"), tr("Ilova matnlari tili.", "Language of the app.")) {
                            LanguagePicker().frame(width: 200)
                        }
                        setting("circle.lefthalf.filled", Brand.blue, tr("Ko'rinish", "Appearance"),
                                tr("\"Tizim\" — Mac oq bo'lsa oq, qora bo'lsa qora.", "\"System\" follows your Mac's light or dark mode.")) {
                            Picker("", selection: $app.theme) {
                                Text(tr("Tizim", "System")).tag("system")
                                Text(tr("Oq", "Light")).tag("light")
                                Text(tr("Qora", "Dark")).tag("dark")
                            }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                        }
                        setting("square.grid.2x2.fill", Brand.orange, tr("Widgetlar", "Widgets"),
                                tr("Ish stolida o'ng tugma → Edit Widgets → My Router. 3 xil uslub bor.", "Right-click the desktop → Edit Widgets → My Router. Three styles.")) {
                            EmptyView()
                        }
                    }
                }

                GroupTitle(text: "Router")
                Card(padding: Space.xs) {
                    VStack(spacing: 0) {
                        setting("safari.fill", Brand.green, tr("Router sayti", "Router website"),
                                tr("Ilovada yo'q sozlamalar shu yerda. Login: root.", "Settings not in this app live here. Login: root.")) {
                            Button { app.openRouterSite() } label: { Label(tr("Ochish", "Open"), systemImage: "arrow.up.right") }
                        }
                        setting("arrow.triangle.2.circlepath", Brand.blue, tr("Ma'lumotlarni yangilash", "Refresh data"),
                                tr("Routerdan hammasini qayta o'qiydi.", "Reloads everything from the router.")) {
                            Button(tr("Yangilash", "Refresh")) { Task { await app.refreshAll() } }.help("⌘R")
                        }
                        setting("arrow.clockwise", Brand.orange, tr("Routerni qayta yuklash", "Restart router"),
                                tr("Internet va Wi-Fi taxminan 2–3 daqiqaga uziladi.", "Internet and Wi-Fi go down for about 2–3 minutes.")) {
                            Button(tr("Qayta yuklash…", "Restart…")) { confirmReboot = true }
                        }
                    }
                }

                GroupTitle(text: tr("Hisob", "Account"))
                Card(padding: Space.xs) {
                    setting("rectangle.portrait.and.arrow.right", Brand.pink, tr("Hisobdan chiqish", "Sign out"),
                            tr("Shu routerning paroli Keychain'dan o'chiriladi. Keyingi safar qayta kiritasiz.", "This router's password is removed from Keychain. You'll enter it again next time.")) {
                        Button(tr("Chiqish", "Sign out"), role: .destructive) { Task { await app.logout() } }
                    }
                }
            }
            .padding(Space.l)
        }
        .confirmationDialog(tr("Router qayta yuklansinmi?", "Restart the router?"), isPresented: $confirmReboot) {
            Button(tr("Qayta yuklash", "Restart"), role: .destructive) {
                Task { await app.perform(tr("Router qayta yuklanmoqda. 2–3 daqiqadan keyin ilova o'zi qayta ulanadi.", "The router is restarting. The app will reconnect in 2–3 minutes.")) { try await $0.reboot() } }
            }
        } message: {
            Text(tr("Uydagi hamma qurilmalar 2–3 daqiqa internetsiz qoladi.", "Every device at home will be offline for 2–3 minutes."))
        }
    }

    func setting<B: View>(_ icon: String, _ colors: [Color], _ title: String, _ text: String, @ViewBuilder control: () -> B) -> some View {
        ListRow {
            HStack(spacing: Space.m - 4) {
                IconTile(symbol: icon, color: colors[0], size: 32, colors: colors)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.primary)
                    Text(text).font(.callout).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.m)
                control()
            }
        }
    }
}
