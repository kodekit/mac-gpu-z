import GPUCore
import SwiftUI

enum Layout {
    static let labelWidth: CGFloat = 96
    static let rowSpacing: CGFloat = 5
}

/// A label and its value. Published specifications are blue-grey; values read from this Mac are not.
struct FieldBox: View {
    let label: String
    let field: Field
    var labelWidth: CGFloat = Layout.labelWidth

    init(_ label: String, _ field: Field, labelWidth: CGFloat = Layout.labelWidth) {
        self.label = label
        self.field = field
        self.labelWidth = labelWidth
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(label).frame(width: labelWidth, alignment: .trailing)
            Text(field.value ?? "—")
                .foregroundStyle(field.value == nil ? AnyShapeStyle(.tertiary) : field.source.isPublishedSpec ? AnyShapeStyle(.blue) : AnyShapeStyle(.primary))
                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 22)
                .background(.background.opacity(0.45), in: .rect(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
        }
        .font(.system(size: 12))
        .help([field.source.label, field.note].compactMap { $0 }.joined(separator: ". "))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue([field.value ?? "Not available", field.source.label].joined(separator: ", "))
    }
}

struct CapabilityMark: View {
    let capability: Capability

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: capability.supported == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(.white, capability.supported == true ? Color.green : Color.gray)
            Text(capability.name).foregroundStyle(capability.supported == true ? .primary : .secondary)
        }
        .font(.system(size: 12)).help(capability.note)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(capability.name)
        .accessibilityValue(capability.supported == true ? "Supported" : "Not supported")
    }
}

struct CapabilityRows: View {
    let capabilities: [Capability]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
            ForEach(Capability.Group.allCases, id: \.self) { group in
                GridRow {
                    Text(group.rawValue).font(.system(size: 12)).frame(width: Layout.labelWidth - 4, alignment: .trailing)
                    ForEach(capabilities.filter { $0.group == group }) { CapabilityMark(capability: $0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A thin line graph. Missing samples leave gaps.
struct Sparkline: View {
    let values: [Double?]
    let range: ClosedRange<Double>
    let capacity: Int

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var drawing = false
            let step = size.width / CGFloat(max(capacity - 1, 1))
            let offset = size.width - step * CGFloat(max(values.count - 1, 0))
            for (index, value) in values.enumerated() {
                guard let value else { drawing = false; continue }
                let span = range.upperBound - range.lowerBound
                let height = span > 0 ? (value - range.lowerBound) / span : 0.5
                let point = CGPoint(x: offset + step * CGFloat(index), y: 1 + (size.height - 2) * (1 - height))
                if drawing { path.addLine(to: point) } else { path.move(to: point) }
                drawing = true
            }
            context.stroke(path, with: .color(.accentColor), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}
