import AppKit
import GPUCore
import Observation
import UniformTypeIdentifiers

enum Tab: String, CaseIterable, Identifiable {
    case card = "Graphics Card", sensors = "Sensors", advanced = "Advanced", validation = "Validation"
    var id: String { rawValue }
}

@MainActor @Observable
final class AppModel {
    let options = LaunchOptions(CommandLine.arguments)
    var tab: Tab
    var selectedID: UInt64? { didSet { if selectedID != oldValue { selectionChanged() } } }
    var interval: Double { didSet { UserDefaults.standard.set(interval, forKey: "interval"); startPolling() } }
    var hiddenSensors: Set<SensorKind> {
        didSet { UserDefaults.standard.set(hiddenSensors.map(\.rawValue), forKey: "hiddenSensors") }
    }
    var errorMessage: String?

    private(set) var snapshot: Snapshot
    private(set) var sheet = SpecSheet()
    private(set) var history = SensorHistory()
    private(set) var logURL: URL?

    @ObservationIgnored private var poller: SensorPoller?
    @ObservationIgnored private var log: FileHandle?

    init() {
        let snapshot = Snapshot.load(options.sample)
        self.snapshot = snapshot
        tab = options.tab ?? .card
        let saved = UserDefaults.standard.double(forKey: "interval")
        interval = Self.intervals.contains(saved) ? saved : 1
        hiddenSensors = Set((UserDefaults.standard.stringArray(forKey: "hiddenSensors") ?? []).compactMap(SensorKind.init(rawValue:)))
        selectedID = snapshot.gpus.first?.id
        selectionChanged()
    }

    static let intervals: [Double] = [0.5, 1, 2, 5]

    var gpu: GPURecord? { snapshot.gpus.first { $0.id == selectedID } }
    var isSample: Bool { snapshot.sample != nil }
    var latest: SensorSample? { history.samples.last }

    func rescan() {
        snapshot = Snapshot.load(options.sample)
        if gpu == nil { selectedID = snapshot.gpus.first?.id } else { selectionChanged() }
    }

    private func selectionChanged() {
        stopLogging()
        sheet = gpu.map { SpecSheetBuilder.build($0, system: snapshot.system) } ?? SpecSheet()
        history = SensorHistory()
        startPolling()
    }

    // MARK: Sensors

    private func startPolling() {
        poller = nil
        guard let gpu else { return }
        let sources = snapshot.sources(for: gpu)
        guard !sources.isEmpty else { return }
        poller = SensorPoller(sources: sources, interval: interval) { [weak self] sample in self?.record(sample) }
    }

    private func record(_ sample: SensorSample) {
        history.append(sample)
        guard let log else { return }
        do { try log.write(contentsOf: Data((CSV.line(sample) + "\n").utf8)) } catch {
            stopLogging()
            errorMessage = "Logging stopped: \(error.localizedDescription)"
        }
    }

    func resetStatistics() { history.resetStatistics() }

    func startLogging() {
        guard let url = chooseFile("MacGPU-Z sensor log.csv", .commaSeparatedText) else { return }
        attempt {
            try Data((CSV.sensorHeader + "\n").utf8).write(to: url)
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            log = handle
            logURL = url
        }
    }

    func stopLogging() {
        try? log?.close()
        log = nil
        logURL = nil
    }

    func exportHistory() {
        guard let url = chooseFile("MacGPU-Z sensors.csv", .commaSeparatedText) else { return }
        let lines = [CSV.sensorHeader] + history.samples.map { CSV.line($0) }
        attempt { try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8) }
    }

    // MARK: Reports

    func report(_ format: Report.Format) -> String {
        let report = Report(version: appVersion, sheet: sheet, system: snapshot.system, sample: latest, isSampleData: isSample)
        return (try? report.render(format)) ?? "Could not create the report."
    }

    func exportReport(_ format: Report.Format) {
        let type: UTType = switch format { case .txt: .plainText; case .csv: .commaSeparatedText; case .json: .json }
        guard let url = chooseFile("MacGPU-Z report.\(format.fileExtension)", type) else { return }
        attempt { try report(format).write(to: url, atomically: true, encoding: .utf8) }
    }

    func copyReport() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report(.txt), forType: .string)
    }

    func saveFirmware() {
        guard let image = gpu?.pci?.firmwareImage,
              let url = chooseFile("\(sheet[.biosVersion].value ?? "GPU").rom", .data) else { return }
        attempt { try image.write(to: url) }
    }

    func openLookup() {
        guard let pci = gpu?.pci else { return }
        let path = String(format: "https://pci-ids.ucw.cz/read/PC/%04x/%04x", pci.vendorID, pci.deviceID)
        if let url = URL(string: path) { NSWorkspace.shared.open(url) }
    }

    // MARK: Screenshot

    func saveScreenshot() {
        guard let png = WindowCapture.png(), let url = chooseFile("MacGPU-Z.png", .png) else { return }
        attempt { try png.write(to: url) }
    }

    // MARK: Helpers

    private func chooseFile(_ name: String, _ type: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { errorMessage = error.localizedDescription }
    }
}

/// Reads sensors off the main thread. Polling stops when this object is released.
private final class SensorPoller {
    private let timer: DispatchSourceTimer

    init(sources: [SensorSource], interval: Double, deliver: @escaping @MainActor (SensorSample) -> Void) {
        timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "sensors", qos: .utility))
        timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(Int(interval * 100)))
        timer.setEventHandler { [timer] in
            let sample = SensorSources.sample(sources)
            DispatchQueue.main.async {
                guard !timer.isCancelled else { return }
                MainActor.assumeIsolated { deliver(sample) }
            }
        }
        timer.resume()
    }

    deinit { timer.cancel() }
}

@MainActor
enum WindowCapture {
    /// Draws the window's own views into a bitmap, which needs no Screen Recording permission.
    static func png() -> Data? {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
              let frame = window.contentView?.superview,
              let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return nil }
        frame.cacheDisplay(in: frame.bounds, to: bitmap)
        return bitmap.representation(using: .png, properties: [:])
    }
}
