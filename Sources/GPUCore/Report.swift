import Foundation

/// A shareable description of one GPU. Every value carries its source.
public struct Report: Encodable, Sendable {
    public enum Format: String, CaseIterable, Identifiable, Sendable {
        case txt = "TXT", csv = "CSV", json = "JSON"
        public var id: String { rawValue }
        public var fileExtension: String { rawValue.lowercased() }
    }

    struct Entry: Encodable, Sendable {
        let section, name: String
        let field: Field
    }
    struct Reading: Encodable, Sendable {
        let sensor, unit: String
        let value: Double?
        let origin: String?
    }
    struct System: Encodable, Sendable { let macOS, build, model, cpu, architecture: String }

    let application: String
    let generated: Date
    let sampleData: Bool
    let system: System
    let fields: [Entry]
    let capabilities: [Capability]
    let sensors: [Reading]

    public init(version: String, sheet: SpecSheet, system: SystemInfo, sample: SensorSample?, isSampleData: Bool, date: Date = Date()) {
        application = "MacGPU-Z \(version)"
        generated = date
        sampleData = isSampleData
        self.system = System(macOS: system.osVersion, build: system.osBuild, model: system.model,
                             cpu: system.cpu, architecture: system.architecture)
        fields = FieldID.allCases.map { Entry(section: $0.section, name: $0.rawValue, field: sheet[$0]) }
        capabilities = sheet.capabilities
        sensors = SensorKind.allCases.map {
            Reading(sensor: $0.rawValue, unit: $0.unit, value: sample?.values[$0], origin: sample?.origins[$0])
        }
    }

    public func render(_ format: Format) throws -> String {
        switch format {
        case .txt: text
        case .csv: csv
        case .json: try json()
        }
    }

    private var rows: [(section: String, name: String, value: String, source: String)] {
        [("System", "macOS", "\(system.macOS) (\(system.build))", DataSource.macOS.label),
         ("System", "Mac Model", system.model, DataSource.macOS.label),
         ("System", "CPU", "\(system.cpu) (\(system.architecture))", DataSource.macOS.label)]
        + FieldID.sections.flatMap { section in
            fields.filter { $0.section == section }.map { ($0.section, $0.name, $0.field.value ?? "Not available", $0.field.source.label) }
        }
        + capabilities.map { ($0.group.rawValue, $0.name, $0.supported.map { $0 ? "Yes" : "No" } ?? "Unknown", $0.note) }
        + sensors.map { reading in
            let value = reading.value.map { String(format: "%g", $0) + (reading.unit.isEmpty ? "" : " \(reading.unit)") }
            return ("Sensors", reading.sensor, value ?? "Not available", reading.origin ?? DataSource.unavailable.label)
        }
    }

    private var text: String {
        var lines = ["\(application) report", generated.formatted(.iso8601)]
        if sampleData { lines.append("SAMPLE DATA: this report does not describe a real card.") }
        var section = ""
        for row in rows {
            if row.section != section { section = row.section; lines += ["", "[\(section)]"] }
            lines.append(row.name.padding(toLength: 26, withPad: " ", startingAt: 0)
                + row.value.padding(toLength: max(36, row.value.count), withPad: " ", startingAt: 0) + "  " + row.source)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private var csv: String {
        let header = sampleData ? ["Section,Name,Value,Source", "Notice,Sample data,Yes,Not a real card"] : ["Section,Name,Value,Source"]
        return (header + rows.map { CSV.line([$0.section, $0.name, $0.value, $0.source]) }).joined(separator: "\n") + "\n"
    }

    private func json() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(self), as: UTF8.self) + "\n"
    }
}

public enum CSV {
    public static let sensorHeader = line(["Time"] + SensorKind.allCases.map { $0.unit.isEmpty ? $0.rawValue : "\($0.rawValue) [\($0.unit)]" })

    public static func line(_ values: [String]) -> String {
        values.map { value in
            value.contains { ",\"\n\r".contains($0) } ? "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : value
        }.joined(separator: ",")
    }

    public static func line(_ sample: SensorSample) -> String {
        line([sample.date.formatted(.iso8601)] + SensorKind.allCases.map { kind in
            sample.values[kind].map { String(format: "%g", $0) } ?? ""
        })
    }
}
