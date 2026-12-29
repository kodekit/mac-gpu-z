import Foundation
import GPUCore

/// `MacGPU-Z --report txt|csv|json` prints a report and exits; anything else opens the window.
/// `--sample nvidia|amd|dual` replaces the detected hardware with labelled sample data.
/// `--tab name` opens on that tab and `--dark` forces dark mode, both for screenshots.
@main
enum Launcher {
    static func main() {
        let options = LaunchOptions(CommandLine.arguments)
        guard let format = options.reportFormat else { return MacGPUZApp.main() }

        let snapshot = Snapshot.load(options.sample)
        for gpu in snapshot.gpus {
            let report = Report(version: appVersion, sheet: SpecSheetBuilder.build(gpu, system: snapshot.system), system: snapshot.system,
                                sample: SensorSources.sample(snapshot.sources(for: gpu)), isSampleData: options.sample != nil)
            print((try? report.render(format)) ?? "Could not create the report.")
        }
        if snapshot.gpus.isEmpty { print("No graphics device was found.") }
    }
}

let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "development"

struct LaunchOptions {
    var reportFormat: Report.Format?
    var sample: SampleData?
    var tab: Tab?
    /// Writes a picture of the window with the app's own Screenshot command, then quits. Used by the build checks.
    var capturePath: String?

    init(_ arguments: [String]) {
        func value(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        reportFormat = value("--report").flatMap { Report.Format(rawValue: $0.uppercased()) }
        sample = value("--sample").flatMap(SampleData.init(rawValue:))
        tab = value("--tab").flatMap { name in Tab.allCases.first { $0.rawValue.lowercased().hasPrefix(name.lowercased()) } }
        capturePath = value("--capture")
    }
}

/// The hardware the app is looking at: this Mac, or a labelled sample.
struct Snapshot {
    let gpus: [GPURecord]
    let system: SystemInfo
    let sample: SampleData?

    static func load(_ sample: SampleData?) -> Snapshot {
        if let sample { return Snapshot(gpus: sample.gpus, system: sample.system, sample: sample) }
        return Snapshot(gpus: HardwareScanner.scan(), system: .current(), sample: nil)
    }

    func sources(for gpu: GPURecord) -> [SensorSource] {
        sample?.sources(for: gpu) ?? SensorSources.all(for: gpu, among: gpus)
    }
}
