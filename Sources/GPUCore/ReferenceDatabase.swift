import Foundation

public struct ChipSpec: Equatable, Sendable {
    public let architecture: String
    public let process: String?
    public let dieSize: Double?          // mm²
    public let transistors: Double?      // billions
}

public struct BoardSpec: Equatable, Sendable {
    public let release: String?
    public let shaders, tmus, rops: Int
    public let rayUnits: Int?
    public let tensorCores: Int?
    public let baseClock, boostClock: Int?   // MHz
    public let memoryType: String
    public let busWidth: Int                 // bits
    public let memorySpeed: Int?             // MT/s
    public let memoryGB: Int?                // nil when the model shipped in several sizes

    public var bandwidth: Double? { memorySpeed.map { Double($0) * Double(busWidth) / 8000 } }

    /// The clock monitoring tools quote, which is a fixed fraction of the transfer rate.
    public var memoryClock: Double? {
        let divisor: Double? = switch memoryType {
        case "GDDR6": 8
        case "GDDR6X": 16
        case "HBM2": 2
        default: nil
        }
        guard let memorySpeed, let divisor else { return nil }
        return Double(memorySpeed) / divisor
    }
}

/// Published specifications. macOS cannot report these, so they are looked up by model and always
/// marked as reference data. Unknown models stay blank rather than borrowing a neighbour's values.
///
/// Sources: Wikipedia "Radeon RX Vega / 5000 / 6000 series", "Radeon Pro", "GeForce RTX 20 / 30 series";
/// hmc-tech.com and NVIDIA's datasheet for the RTX A2000. Checked 2026-12-29.
public enum ReferenceDatabase {
    public struct Identity: Equatable, Sendable {
        public let chip: String
        /// Board names sharing this PCI ID, as written in pci.ids.
        public let names: String
        /// True when the ID belongs to several models, so it cannot name the card by itself.
        public var isAmbiguous: Bool { names.isEmpty || names.contains("/") }
    }

    private static let identities: [UInt32: Identity] = {
        var result: [UInt32: Identity] = [:]
        for line in DeviceNames.table.split(separator: "\n") {
            let halves = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let ids = halves[0].split(separator: " ", maxSplits: 2)
            guard halves.count == 2, ids.count == 3,
                  let vendor = UInt32(ids[0], radix: 16), let device = UInt32(ids[1], radix: 16) else { continue }
            result[vendor << 16 | device] = Identity(chip: String(ids[2]), names: String(halves[1]))
        }
        return result
    }()

    public static func identity(vendor: UInt16, device: UInt16) -> Identity? {
        identities[UInt32(vendor) << 16 | UInt32(device)]
    }

    public static func chip(_ name: String) -> ChipSpec? {
        if let exact = chips[name] { return exact }
        // Families whose individual dies are not listed: only the architecture is certain.
        let families: [(String, ChipSpec)] = [
            ("GP", .init(architecture: "Pascal", process: nil, dieSize: nil, transistors: nil)),
            ("GV", .init(architecture: "Volta", process: nil, dieSize: nil, transistors: nil)),
            ("TU", .init(architecture: "Turing", process: "12 nm", dieSize: nil, transistors: nil)),
            ("GA100", .init(architecture: "Ampere", process: "7 nm", dieSize: nil, transistors: nil)),
            ("GA", .init(architecture: "Ampere", process: "8 nm", dieSize: nil, transistors: nil)),
            ("AD", .init(architecture: "Ada Lovelace", process: nil, dieSize: nil, transistors: nil)),
            ("GB", .init(architecture: "Blackwell", process: nil, dieSize: nil, transistors: nil)),
            ("Vega", .init(architecture: "GCN 5", process: nil, dieSize: nil, transistors: nil)),
            ("Navi 1", .init(architecture: "RDNA", process: "7 nm", dieSize: nil, transistors: nil)),
            ("Navi 2", .init(architecture: "RDNA 2", process: nil, dieSize: nil, transistors: nil)),
            ("Navi 3", .init(architecture: "RDNA 3", process: nil, dieSize: nil, transistors: nil)),
            ("Navi 4", .init(architecture: "RDNA 4", process: nil, dieSize: nil, transistors: nil)),
        ]
        return families.first { name.hasPrefix($0.0) }?.1
    }

    /// Finds a board by exact model name, ignoring vendor prefixes such as "AMD" and "NVIDIA".
    public static func board(named name: String) -> BoardSpec? { boards[normalized(name)] }

    static func normalized(_ name: String) -> String {
        name.lowercased()
            .split(separator: " ")
            .filter { !["amd", "nvidia", "geforce"].contains($0) }
            .joined(separator: " ")
    }

    private static let chips: [String: ChipSpec] = [
        "Ellesmere": .init(architecture: "GCN 4", process: "14 nm", dieSize: 232, transistors: 5.7),
        "Baffin": .init(architecture: "GCN 4", process: "14 nm", dieSize: nil, transistors: 3.0),
        "Vega 10": .init(architecture: "GCN 5", process: "14 nm", dieSize: 486, transistors: 12.5),
        "Vega 20": .init(architecture: "GCN 5.1", process: "7 nm", dieSize: 331, transistors: 13.23),
        "Navi 10": .init(architecture: "RDNA", process: "7 nm", dieSize: 251, transistors: 10.3),
        "Navi 14": .init(architecture: "RDNA", process: "7 nm", dieSize: 158, transistors: 6.4),
        "Navi 21": .init(architecture: "RDNA 2", process: "7 nm", dieSize: 520, transistors: 26.8),
        "Navi 23": .init(architecture: "RDNA 2", process: "7 nm", dieSize: 237, transistors: 11.06),
        "TU102": .init(architecture: "Turing", process: "12 nm", dieSize: 754, transistors: 18.6),
        "TU104": .init(architecture: "Turing", process: "12 nm", dieSize: 545, transistors: 13.6),
        "TU106": .init(architecture: "Turing", process: "12 nm", dieSize: 445, transistors: 10.8),
        "GA102": .init(architecture: "Ampere", process: "8 nm", dieSize: 628.4, transistors: 28.3),
        "GA104": .init(architecture: "Ampere", process: "8 nm", dieSize: 392.5, transistors: 17.4),
        "GA106": .init(architecture: "Ampere", process: "8 nm", dieSize: 276, transistors: 13.25),
    ]

    private static func amd(_ release: String?, _ cores: (Int, Int, Int), ra: Int? = nil, _ base: Int?, _ boost: Int?,
                            _ type: String, _ bus: Int, _ speed: Int?, gb: Int?) -> BoardSpec {
        BoardSpec(release: release, shaders: cores.0, tmus: cores.1, rops: cores.2, rayUnits: ra, tensorCores: nil,
                  baseClock: base, boostClock: boost, memoryType: type, busWidth: bus, memorySpeed: speed, memoryGB: gb)
    }

    private static func nvidia(_ release: String?, _ cores: (Int, Int, Int), rt: Int, tensor: Int, _ base: Int, _ boost: Int,
                               _ type: String, _ bus: Int, _ speed: Int, gb: Int) -> BoardSpec {
        BoardSpec(release: release, shaders: cores.0, tmus: cores.1, rops: cores.2, rayUnits: rt, tensorCores: tensor,
                  baseClock: base, boostClock: boost, memoryType: type, busWidth: bus, memorySpeed: speed, memoryGB: gb)
    }

    /// Keys are `normalized` names; core tuples are shaders, TMUs, ROPs.
    private static let boards: [String: BoardSpec] = [
        "radeon rx vega 56": amd("Aug 2017", (3584, 224, 64), 1156, 1471, "HBM2", 2048, 1600, gb: 8),
        "radeon rx vega 64": amd("Aug 2017", (4096, 256, 64), 1247, 1546, "HBM2", 2048, 1890, gb: 8),
        "radeon vii": amd("Feb 2019", (3840, 240, 64), 1400, 1800, "HBM2", 4096, 2000, gb: 16),
        "radeon rx 5500 xt": amd("Dec 2019", (1408, 88, 32), 1717, 1845, "GDDR6", 128, 14000, gb: nil),
        "radeon rx 5600 xt": amd("Jan 2020", (2304, 144, 64), 1375, 1560, "GDDR6", 192, nil, gb: 6),
        "radeon rx 5700": amd("Jul 2019", (2304, 144, 64), 1465, 1725, "GDDR6", 256, 14000, gb: 8),
        "radeon rx 5700 xt": amd("Jul 2019", (2560, 160, 64), 1605, 1905, "GDDR6", 256, 14000, gb: 8),
        "radeon rx 6600": amd("Oct 2021", (1792, 112, 64), ra: 28, 1626, 2491, "GDDR6", 128, 14000, gb: 8),
        "radeon rx 6600 xt": amd("Aug 2021", (2048, 128, 64), ra: 32, 1968, 2589, "GDDR6", 128, 16000, gb: 8),
        "radeon rx 6650 xt": amd("May 2022", (2048, 128, 64), ra: 32, 2055, 2635, "GDDR6", 128, 17500, gb: 8),
        "radeon rx 6800": amd("Nov 2020", (3840, 240, 96), ra: 60, 1700, 2105, "GDDR6", 256, 16000, gb: 16),
        "radeon rx 6800 xt": amd("Nov 2020", (4608, 288, 128), ra: 72, 1825, 2250, "GDDR6", 256, 16000, gb: 16),
        "radeon rx 6900 xt": amd("Dec 2020", (5120, 320, 128), ra: 80, 1825, 2250, "GDDR6", 256, 16000, gb: 16),
        "radeon rx 6950 xt": amd("May 2022", (5120, 320, 128), ra: 80, 1890, 2310, "GDDR6", 256, 18000, gb: 16),
        "radeon pro vega ii": amd("Dec 2019", (4096, 256, 64), nil, 1720, "HBM2", 4096, 2000, gb: 32),
        "radeon pro 5300m": amd("Nov 2019", (1280, 80, 32), 1000, 1250, "GDDR6", 128, 12000, gb: 4),
        "radeon pro 5500m": amd("Nov 2019", (1536, 96, 32), 1000, 1300, "GDDR6", 128, nil, gb: nil),
        "radeon pro 5500 xt": amd("Aug 2020", (1536, 96, 32), 1187, 1757, "GDDR6", 128, nil, gb: 8),
        "radeon pro 5700": amd("Aug 2020", (2304, 144, 64), 1243, 1350, "GDDR6", 256, 12000, gb: 8),
        "radeon pro 5700 xt": amd("Aug 2020", (2560, 160, 64), 1243, 1499, "GDDR6", 256, nil, gb: 16),
        "radeon pro w5500x": amd("2020", (1536, 96, 32), nil, 1757, "GDDR6", 128, 14000, gb: 8),
        "radeon pro w5700x": amd("Dec 2019", (2560, 160, 64), 1243, 1860, "GDDR6", 256, 14000, gb: 16),
        // 128 TMUs: four per compute unit. Wikipedia's 124 does not match its 32 units.
        "radeon pro w6600x": amd("Mar 2022", (2048, 128, 64), ra: 32, 2068, 2479, "GDDR6", 128, 16000, gb: 8),
        "radeon pro w6800x": amd("Aug 2021", (3840, 240, 96), ra: 60, 1800, 2087, "GDDR6", 256, 16000, gb: 32),
        "radeon pro w6900x": amd("Aug 2021", (5120, 320, 128), ra: 80, 1825, 2171, "GDDR6", 256, 16000, gb: 32),

        "rtx a2000": nvidia("Aug 2021", (3328, 104, 48), rt: 26, tensor: 104, 562, 1200, "GDDR6", 192, 12000, gb: 6),
        "rtx 2060 super": nvidia("Jul 2019", (2176, 136, 64), rt: 34, tensor: 272, 1470, 1650, "GDDR6", 256, 14000, gb: 8),
        "rtx 2070": nvidia("Oct 2018", (2304, 144, 64), rt: 36, tensor: 288, 1410, 1620, "GDDR6", 256, 14000, gb: 8),
        "rtx 2070 super": nvidia("Jul 2019", (2560, 160, 64), rt: 40, tensor: 320, 1605, 1770, "GDDR6", 256, 14000, gb: 8),
        "rtx 2080": nvidia("Sep 2018", (2944, 184, 64), rt: 46, tensor: 368, 1515, 1710, "GDDR6", 256, 14000, gb: 8),
        "rtx 2080 super": nvidia("Jul 2019", (3072, 192, 64), rt: 48, tensor: 384, 1650, 1815, "GDDR6", 256, 15500, gb: 8),
        "rtx 2080 ti": nvidia("Sep 2018", (4352, 272, 88), rt: 68, tensor: 544, 1350, 1545, "GDDR6", 352, 14000, gb: 11),
        "rtx 3070": nvidia("Oct 2020", (5888, 184, 96), rt: 46, tensor: 184, 1500, 1725, "GDDR6", 256, 14000, gb: 8),
        "rtx 3080": nvidia("Sep 2020", (8704, 272, 96), rt: 68, tensor: 272, 1440, 1710, "GDDR6X", 320, 19000, gb: 10),
        "rtx 3090": nvidia("Sep 2020", (10496, 328, 112), rt: 82, tensor: 328, 1395, 1695, "GDDR6X", 384, 19500, gb: 24),
    ]
}
