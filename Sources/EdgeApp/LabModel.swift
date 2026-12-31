import SwiftUI
import Combine
import UniformTypeIdentifiers
import EdgeCapture
import EdgeMetrics
import EdgeUSB

protocol Monitor: AnyObject {
    var onState: ((USBState) -> Void)? { get set }
    var onSample: ((USBSample) -> Void)? { get set }
    func start()
    func stop()
}
extension EdgeUSBMonitor: Monitor {}

enum Focus: String, CaseIterable {
    case both = "Beide", left = "Links", right = "Rechts"
}
enum RunKind: String {
    case rest = "Ruhetest", full = "Kompletttest"
}

/// Keep the finished capture for export. Incomplete runs never replace a result.
struct CompletedRun: Identifiable {
    let id = UUID()
    enum DataSet {
        case full(Capture, Report)
        case rest(RestCapture, RestReport)
    }
    var data: DataSet
    var leftObservation: Observation = .open
    var rightObservation: Observation = .open
    var full: Report? { if case let .full(_, r) = data { return r }; return nil }
    var rest: RestReport? { if case let .rest(_, r) = data { return r }; return nil }
    var kind: RunKind { full == nil ? .rest : .full }
    var source: Source { switch data { case .full(_, let r): return r.source; case .rest(_, let r): return r.source } }
    var started: Date { switch data { case .full(_, let r): return r.started; case .rest(_, let r): return r.started } }
    var profile: String { full?.profile ?? rest?.profile ?? "Unbekannt" }
    var firmware: String? { full?.firmware ?? rest?.firmware }
    var count: Int { full?.frameCount ?? rest?.frameCount ?? 0 }
    var longRest: Bool {
        switch data {
        case .full(let capture, _): return capture.restDuration == 30
        case .rest(let capture, _): return capture.duration == 30
        }
    }
    func json(includePoints: Bool) throws -> Data {
        switch data {
        case .full(let c, let r):
            return try includePoints ? c.report(margin: r.margin, includePoints: true).json() : r.json()
        case .rest(let c, let r):
            return try includePoints ? c.report(includePoints: true).json() : r.json()
        }
    }
}

/// Keep each 50 ms peak including packets that fall between screen redraws.
struct PeakTrace {
    static let capacity = 60
    struct Bin {
        let slot: Double
        var left: Double
        var right: Double
    }
    private(set) var bins = [Bin]()
    private var lastTime: Double?

    var ages: [Double] {
        guard let last = bins.last else { return [] }
        return bins.map { last.slot - $0.slot }
    }

    func ceiling(focus: Focus, leftZone: Double, rightZone: Double) -> Double {
        let l = focus == .right ? 0 : max(leftZone / 100, bins.map(\.left).max() ?? 0)
        let r = focus == .left ? 0 : max(rightZone / 100, bins.map(\.right).max() ?? 0)
        return [0.05, 0.1, 0.2, 0.5, 1, 1.5].first { $0 >= max(l, r) } ?? 1.5
    }

    mutating func add(_ f: Frame) {
        if let lastTime, f.time < lastTime || f.time - lastTime > 0.200_001 { bins.removeAll() }
        lastTime = f.time
        let slot = floor(f.time * 20)
        let l = f.left.radius, r = f.right.radius
        if let last = bins.last, slot == last.slot {
            let i = bins.count - 1
            bins[i].left = max(last.left,l)
            bins[i].right = max(last.right,r)
        } else {
            bins.append(Bin(slot: slot, left:l, right:r))
            while let first = bins.first, slot - first.slot >= Double(Self.capacity) { bins.removeFirst() }
        }
    }
}

@MainActor
final class LabModel: ObservableObject {
    let frameStream = PassthroughSubject<Frame, Never>()
    @Published private(set) var source: Source = .simulation
    @Published private(set) var state: USBState = .searching
    @Published private(set) var session: Capture?
    @Published private(set) var quick: RestCapture?
    @Published private(set) var history = [CompletedRun]()
    @Published private(set) var selectedID: UUID?
    @Published var showingReport = false
    @Published var notice: String?
    @Published var zoom = 10
    @Published var focus: Focus = .both
    @Published private(set) var zone = 3.0
    @Published private(set) var rightZone = 3.0
    @Published private(set) var linked = true
    @Published var profile = ""
    @Published var longRest = false
    @Published var diagnostics = false
    @Published var showTrail = true
    @Published private(set) var frozen = false
    @Published private(set) var exporting = false
    @Published private(set) var margin = 0.5
    @Published private(set) var lostConnection = false

    private(set) var trail = [Frame]()
    private(set) var trace = PeakTrace()
    private(set) var rate: Int?
    private(set) var gap: Double?
    private var latest: Frame?
    private var rateFrom: Double?
    private var count = 0
    private var maxGap = 0.0
    private var started = 0.0
    private var demoTick = 0
    private var timer: Timer?
    private var usb: Monitor?
    private var monitorGeneration = UUID()
    private let makeUSB: () -> Monitor
    private var menuOpen = false
    private var previousZoom = 10
    private var previousFocus: Focus = .both

    init(makeUSB: @escaping () -> Monitor = { EdgeUSBMonitor() }) { self.makeUSB = makeUSB }

    var demo: Bool { source == .simulation }
    var recording: Bool { (session != nil && session?.phase != .complete) || (quick != nil && quick?.complete == false) }
    var connected: Bool { if case .connected = state { return true }; return false }
    var firmware: String? { if case let .connected(fw) = state { return fw }; return nil }
    var canStart: Bool { !recording && !frozen && (demo || (connected && latest != nil)) }
    var point: Frame? { trail.last }
    var runs: [CompletedRun] { history.filter { $0.source == source } }
    var selected: CompletedRun? { history.first { $0.id == selectedID && $0.source == source } }
    var result: Report? { selected?.full }
    var quickDuration: Int { longRest ? 30 : 10 }
    var earlier: CompletedRun? {
        guard let current = selected, demo || (current.profile != "Unbekannt" && current.firmware != nil) else { return nil }
        return runs.first { candidate in
            return candidate.started < current.started && candidate.kind == current.kind &&
                current.longRest == candidate.longRest && candidate.profile == current.profile && candidate.firmware == current.firmware
        }
    }

    func appear() {
        guard timer == nil else { return }
        let tick = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(now: ProcessInfo.processInfo.systemUptime) }
        }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }

    func close() {
        menuOpen = false
        timer?.invalidate()
        timer = nil
        cancel()
        stopUSB()
        state = .searching
        source = .simulation
        selectedID = runs.first?.id
        lostConnection = false
    }

    private func stopUSB() {
        monitorGeneration = UUID()
        usb?.onState = nil
        usb?.onSample = nil
        usb?.stop()
        usb = nil
    }

    func select(_ next: Source) {
        guard !recording else { return }
        let changing = source != next
        stopUSB()
        showingReport = false
        clearSignal()
        state = .searching
        notice = nil
        source = next
        if changing {
            selectedID = runs.first?.id
            lostConnection = false
            // Prevent a demonstration setting from being mistaken for a measured threshold.
            zone = 3; rightZone = 3; linked = true
            session = nil; quick = nil
            margin = selected?.full.map { $0.margin * 100 } ?? 0.5
        }
        guard next == .usb else { return }
        let token = monitorGeneration
        let device = makeUSB()
        device.onState = { [weak self] value in
            guard let self, !self.demo, self.monitorGeneration == token else { return }
            let wasConnected = self.connected
            self.state = value
            if !self.connected {
                if wasConnected { self.lostConnection = true }
                if self.recording {
                    self.cancel()
                    self.notice = "USB-Signal unterbrochen. Nur der laufende Test wurde verworfen."
                }
                self.clearSignal()
            } else {
                self.lostConnection = false
            }
        }
        device.onSample = { [weak self] data in
            guard let self, !self.demo, self.monitorGeneration == token, self.connected else { return }
            self.accept(Frame(time: data.time, lx: data.lx, ly: data.ly, rx: data.rx, ry: data.ry))
        }
        usb = device
        device.start()
    }

    private func clearSignal() {
        latest = nil
        frozen = false
        trail = []
        trace = PeakTrace()
        rateFrom = nil
        count = 0
        maxGap = 0
        rate = nil
        gap = nil
    }

    func freeze() {
        guard !recording, !showingReport, frozen || point != nil else { return }
        if frozen { trace = PeakTrace(); trail = [] }
        frozen.toggle()
    }

    func repeatRun(_ run: CompletedRun) {
        guard run.source == source, run.id == selectedID else { return }
        start(run.kind, extended: run.longRest)
    }

    func start(_ kind: RunKind = .full, extended: Bool? = nil) {
        guard canStart else { return }
        notice = nil
        showingReport = false
        previousZoom = zoom
        previousFocus = focus
        zoom = 20
        focus = .both
        clearSignal()
        demoTick = 0
        started = ProcessInfo.processInfo.systemUptime
        let label = profile.trimmingCharacters(in: .whitespacesAndNewlines)
        session = nil; quick = nil
        switch kind {
        case .full: session = Capture(source: source, firmware: firmware, profile: label, longRest: extended ?? longRest)
        case .rest: quick = RestCapture(source: source, firmware: firmware, profile: label, longRest: extended ?? longRest)
        }
    }

    func cancel() {
        if session != nil || quick != nil { zoom = previousZoom; focus = previousFocus }
        session = nil; quick = nil
        showingReport = false
        notice = nil
        clearSignal()
    }

    private func finish(_ data: CompletedRun.DataSet) {
        let run = CompletedRun(data: data)
        if runs.count >= 6, let oldest = runs.last { history.removeAll { $0.id == oldest.id } }
        history.insert(run, at: 0)
        zoom = previousZoom
        focus = previousFocus
        show(run.id)
    }

    func show(_ id: UUID) {
        guard !recording, let run = runs.first(where: { $0.id == id }) else { return }
        if frozen { freeze() }
        selectedID = id
        if let r = run.full { margin = r.margin * 100 }
        notice = nil
        showingReport = true
        trail = []
        trace = PeakTrace()
    }

    private func accept(_ f: Frame) {
        if latest == nil && (showingReport || menuOpen) { objectWillChange.send() }
        if let latest { maxGap = max(maxGap, f.time - latest.time) }
        if let rateFrom {
            count += 1
            if f.time - rateFrom >= 1 {
                rate = Int((Double(count) / (f.time - rateFrom)).rounded())
                gap = maxGap * 1000
                maxGap = 0
                count = 0
                self.rateFrom = f.time
            }
        } else { rateFrom = f.time }
        latest = f
        if !frozen && !showingReport && !menuOpen { frameStream.send(f) }
        if !frozen && !showingReport { trace.add(f) }
        guard recording else { return }
        do {
            if let quick {
                try quick.feed(f)
                if quick.complete { finish(.rest(quick, try quick.report())) }
            } else if let session {
                let previous = session.phase
                try session.feed(f)
                if session.phase != previous {
                    trail = []; trace = PeakTrace()
                    zoom = 1
                    if session.phase == .complete { finish(.full(session, try session.report(margin: margin / 100))) }
                }
            }
        } catch {
            cancel()
            notice = error.localizedDescription
        }
    }

    func setMenuOpen(_ value:Bool) {
        menuOpen = value
        if value { trail.removeAll(); trace = PeakTrace() }
    }

    func refresh(now: Double) {
        guard !showingReport, !frozen, !menuOpen || recording else { return }
        if demo {
            if recording {
                let goal = Int((now - started) * Double(Simulation.rate))
                while demoTick <= goal && recording {
                    accept(Simulation.frame(tick: demoTick, longRest: quick != nil || session?.restDuration == 30))
                    demoTick += 1
                }
            } else {
                latest = Simulation.preview(time: now)
                if let latest { trace.add(latest); frameStream.send(latest) }
                rate = nil; gap = nil
            }
        }
        guard !showingReport, let latest, latest.time != trail.last?.time else { return }
        objectWillChange.send()
        trail.append(latest)
        if trail.count > 47 { trail.removeFirst(trail.count - 47) }
    }

    func changeMargin(_ percent: Double) {
        guard let index = history.firstIndex(where: { $0.id == selectedID }),
              case let .full(c, report) = history[index].data else { return }
        do {
            let updated = try report.withMargin(percent / 100)
            if updated.left.stats.candidatePercent != report.left.stats.candidatePercent { history[index].leftObservation = .open }
            if updated.right.stats.candidatePercent != report.right.stats.candidatePercent { history[index].rightObservation = .open }
            margin = percent
            history[index].data = .full(c, updated)
        } catch { notice = error.localizedDescription }
    }

    func observe(_ value: Observation, for id: UUID, left: Bool) {
        guard id == selectedID, let index = history.firstIndex(where: { $0.id == id }),
              let report = history[index].full,
              (left ? report.left : report.right).stats.candidatePercent != nil else { return }
        if left { history[index].leftObservation = value }
        else { history[index].rightObservation = value }
    }

    func setLinked(_ active: Bool) {
        if active { rightZone = zone }
        linked = active
    }

    func setZone(_ percent: Double, left: Bool = true) {
        let value = min(20, max(0, percent))
        if linked || left { zone = value }
        if linked || !left { rightZone = value }
        fitZone()
    }

    func fitZone() {
        let value = focus == .both ? max(zone,rightZone) : (focus == .left ? zone : rightZone)
        if value > 0 { zoom = [20,10,5,1].first(where: { Double($0) * value <= 90 }) ?? 1 }
    }

    func previewResult() {
        guard let report = result, let l = report.left.stats.candidatePercent,
              let r = report.right.stats.candidatePercent else { return }
        zone = Double(l); rightZone = Double(r); linked = l == r
        focus = .both
        fitZone()
        showingReport = false
        notice = "Testwerte als Ringe eingeblendet. Die Darstellung ändert keine Einstellungen."
    }

    func exportReport() {
        guard let run = selected, !exporting else { return }
        let panel = NSSavePanel()
        panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        panel.allowedContentTypes = [.json]
        let stamp = ISO8601DateFormatter().string(from: run.started).replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "ALFRED-\(demo ? "Simulation" : "USB")-\(run.kind.rawValue)-\(stamp).json"
        panel.title = "Stickanalyse sichern"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let include = diagnostics
        exporting = true
        Task {
            defer { exporting = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try run.json(includePoints: include).write(to: url, options: .atomic)
                }.value
                notice = "Lokal gesichert als " + url.lastPathComponent
            } catch { notice = "Export fehlgeschlagen. " + error.localizedDescription }
        }
    }
}
