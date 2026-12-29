import GPUCore
import SwiftUI

struct CardTab: View {
    let model: AppModel
    private var sheet: SpecSheet { model.sheet }

    var body: some View {
        VStack(spacing: Layout.rowSpacing) {
            HStack {
                FieldBox("Name", sheet[.name])
                Button("Lookup", action: model.openLookup).disabled(model.gpu?.pci == nil)
                    .help("Open this device ID in the public PCI ID database")
            }
            pair(.chip, .revision)
            pair(.architecture, .process)
            pair(.dieSize, .transistors)
            HStack {
                FieldBox("BIOS Version", sheet[.biosVersion])
                Button("Save BIOS", systemImage: "square.and.arrow.down", action: model.saveFirmware).labelStyle(.iconOnly)
                    .disabled(model.gpu?.pci?.firmwareImage == nil).help("Save the card firmware published by the driver")
                FieldBox("UEFI", sheet[.uefi], labelWidth: 34).frame(width: 100)
            }
            pair(.subvendor, .deviceID)
            row(FieldBox("ROPs / TMUs", joined(.rops, .tmus)), FieldBox("Bus Interface", sheet[.busInterface]))
            pair(.shaders, .releaseDate)
            pair(.pixelFillrate, .textureFillrate)
            pair(.memoryType, .busWidth)
            pair(.memorySize, .bandwidth)
            FieldBox("Driver Version", sheet[.driver].value == nil ? Field("No macOS driver for this card", .macOS, note: sheet[.driver].note) : sheet[.driver])
            clocks("GPU Clock", live(.coreClock), live(.memoryClock), nil)
            clocks("Default Clock", sheet[.defaultClock], sheet[.defaultMemoryClock], sheet[.boostClock])
            CapabilityRows(capabilities: sheet.capabilities).padding(.top, 5)
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                Label("Read from this Mac", systemImage: "circle.fill").foregroundStyle(.primary)
                Label("Published specification", systemImage: "circle.fill").foregroundStyle(.blue)
                Text("Point at any value for its source.").foregroundStyle(.secondary)
            }
            .font(.system(size: 10)).imageScale(.small)
        }
    }

    private func row(_ left: FieldBox, _ right: FieldBox) -> some View { HStack(spacing: 6) { left; right } }

    private func pair(_ left: FieldID, _ right: FieldID) -> some View {
        row(FieldBox(left.rawValue, sheet[left]), FieldBox(right.rawValue, sheet[right]))
    }

    private func clocks(_ title: String, _ core: Field, _ memory: Field, _ boost: Field?) -> some View {
        HStack(spacing: 6) {
            FieldBox(title, core).frame(width: Layout.columnWidth)
            FieldBox("Memory", memory, labelWidth: 52)
            FieldBox("Boost", boost ?? .missing("macOS reports one live GPU clock, which already includes boost."), labelWidth: 40)
        }
    }

    private func joined(_ first: FieldID, _ second: FieldID) -> Field {
        guard let a = sheet[first].value, let b = sheet[second].value else { return .missing() }
        return Field("\(a) / \(b)", sheet[first].source)
    }

    private func live(_ kind: SensorKind) -> Field {
        Field(model.latest?.values[kind].map(kind.format), .driver, note: kind.unavailableReason(ifMissing: model.latest))
    }
}

extension SensorKind {
    func unavailableReason(ifMissing sample: SensorSample?) -> String? { sample?.values[self] == nil ? unavailableReason : nil }
}

struct SensorsTab: View {
    @Bindable var model: AppModel

    private var visible: [SensorKind] { SensorKind.allCases.filter { !model.hiddenSensors.contains($0) } }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("Refresh every", selection: $model.interval) {
                    ForEach(AppModel.intervals, id: \.self) { Text("\($0.formatted()) s").tag($0) }
                }
                .fixedSize()
                Spacer()
                Menu("Show") {
                    ForEach(SensorKind.allCases) { kind in
                        Toggle(kind.rawValue, isOn: Binding(
                            get: { !model.hiddenSensors.contains(kind) },
                            set: { if $0 { model.hiddenSensors.remove(kind) } else { model.hiddenSensors.insert(kind) } }))
                    }
                }
                .fixedSize()
                Button("Reset", action: model.resetStatistics).help("Restart minimum, maximum and average")
                Button("Export CSV…", action: model.exportHistory).disabled(model.history.samples.isEmpty)
                if model.logURL == nil {
                    Button("Log to File…", action: model.startLogging).disabled(model.history.samples.isEmpty)
                } else {
                    Button("Stop Logging", role: .destructive, action: model.stopLogging)
                }
            }
            VStack(spacing: 0) {
                row(Text("Sensor"), ["Current", "Min", "Max", "Average"].map { Text($0) }, Text("History"))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).padding(.bottom, 4)
                ForEach(visible) { kind in
                    Divider()
                    reading(kind).frame(height: 33)
                }
            }
            .font(.system(size: 12).monospacedDigit())
            Spacer(minLength: 0)
            if model.history.statistics.isEmpty {
                Text(model.gpu?.driver == nil
                     ? "macOS has no driver for this card, so nothing reports its sensors. The optional MacGPUZProbe extension can add temperature on NVIDIA Pascal and Turing cards."
                     : "The driver for this card is not reporting any sensors.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Fixed column widths keep the table steady and cheap to update while values change.
    private func row(_ name: Text, _ values: [Text], _ history: some View) -> some View {
        HStack(spacing: 8) {
            name.frame(width: 140, alignment: .leading)
            ForEach(values.indices, id: \.self) { values[$0].frame(width: 68, alignment: .trailing) }
            history.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func reading(_ kind: SensorKind) -> some View {
        if let statistics = model.history.statistics[kind] {
            let current = model.latest?.values[kind]
            row(Text(kind.rawValue),
                [Text(current.map(kind.format) ?? "—").fontWeight(.semibold), Text(kind.format(statistics.minimum)),
                 Text(kind.format(statistics.maximum)), Text(kind.format(statistics.average))],
                Sparkline(values: model.history.series(kind).suffix(Layout.graphSamples),
                          range: kind.unit == "%" ? 0...100 : statistics.minimum...statistics.maximum,
                          capacity: Layout.graphSamples).frame(height: 25))
                .help("Source: \(model.latest?.origins[kind] ?? "none")")
        } else {
            HStack(spacing: 8) {
                Text(kind.rawValue).foregroundStyle(.secondary).frame(width: 140, alignment: .leading)
                Text("Not available").foregroundStyle(.tertiary)
                Spacer()
            }
            .help(kind.unavailableReason)
        }
    }
}

struct AdvancedTab: View {
    let model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                section("PCI and firmware", fields([.vendor, .deviceID, .subsystemID, .revision, .classCode, .location, .busInterface, .biosVersion, .uefi]))
                section("GPU and memory", fields([.rayUnits, .tensorCores, .memorySpeed]))
                section("Driver", fields([.driver, .driverBundle, .metalSupport]))
                section("Metal device", metal)
                section("This Mac", system)
            }
            .padding(.trailing, 10)
        }
    }

    private func fields(_ ids: [FieldID]) -> [(String, Field)] { ids.map { ($0.rawValue, model.sheet[$0]) } }

    private var metal: [(String, Field)] {
        guard let metal = model.gpu?.metal else { return [("Metal", .missing("No Metal driver is loaded for this card."))] }
        return [
            ("GPU Families", Field(metal.families.joined(separator: ", "), .driver)),
            ("Working Set", Field(SpecSheetBuilder.memory(metal.workingSetBytes), .driver, note: "Memory Metal recommends using at once")),
            ("Largest Buffer", Field(SpecSheetBuilder.memory(metal.maxBufferBytes), .driver)),
            ("Unified Memory", Field(metal.hasUnifiedMemory ? "Yes" : "No", .driver)),
            ("Removable", Field(metal.isRemovable ? "Yes" : "No", .driver)),
            ("OpenCL", Field(model.gpu?.openCLVersion, .driver)),
        ]
    }

    private var system: [(String, Field)] {
        let system = model.snapshot.system
        return [
            ("macOS", Field("\(system.osVersion) (\(system.osBuild))", .macOS)),
            ("Mac Model", Field(system.model, .macOS)),
            ("CPU", Field("\(system.cpu) (\(system.architecture))", .macOS)),
            ("Graphics Devices", Field("\(model.snapshot.gpus.count)", .macOS)),
        ]
    }

    private func section(_ title: String, _ rows: [(String, Field)]) -> some View {
        VStack(alignment: .leading, spacing: Layout.rowSpacing) {
            Text(title).font(.system(size: 13, weight: .semibold))
            ForEach(rows, id: \.0) { FieldBox($0.0, $0.1, labelWidth: 150) }
        }
    }
}

struct ValidationTab: View {
    let model: AppModel
    @State private var format = Report.Format.txt
    /// Generated on demand, not on every sensor tick, so it stays still while being read or selected.
    @State private var report = ""

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Picker("Format", selection: $format) { ForEach(Report.Format.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).fixedSize()
                Spacer()
                Button("Refresh", action: generate).help("Update the sensor readings in this report")
                Button("Copy", action: model.copyReport).help("Copy the text report")
                ShareLink("Share", item: report)
                Button("Export…") { model.exportReport(format) }.buttonStyle(.borderedProminent)
            }
            ScrollView([.vertical, .horizontal]) {
                Text(report).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            .background(.background.opacity(0.45), in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            Text("Reports stay on this Mac unless you share them. They contain no serial numbers.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .onAppear(perform: generate)
        .onChange(of: format, generate)
        .onChange(of: model.selectedID, generate)
    }

    private func generate() { report = model.report(format) }
}
