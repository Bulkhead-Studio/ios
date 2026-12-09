// Native SwiftUI Markdown renderer for Messanen's formatted policy summaries.
// Parses block headings (`###`), bullet lists (`- ` / `* `), and inline Markdown (**bold**,
// *italic*, `code`) with full RTL Hebrew + LTR English typography support.

import BulkheadUI
import SwiftUI

struct MarkdownPolicyView: View {
    let markdown: String
    var compact: Bool = false
    var onRemoveBullet: ((Int) -> Void)? = nil

    private enum Block: Identifiable {
        case heading(id: Int, text: String)
        case bullet(id: Int, text: String, isException: Bool)
        case note(id: Int, text: String)

        var id: Int {
            switch self {
            case .heading(let id, _), .bullet(let id, _, _), .note(let id, _):
                return id
            }
        }
    }

    private var blocks: [Block] {
        var result: [Block] = []
        var inExceptions = false
        let lines = markdown.components(separatedBy: .newlines)
        for (idx, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#") {
                let title = line.drop(while: { $0 == "#" || $0 == " " })
                let text = String(title)
                let lowered = text.lowercased()
                inExceptions = lowered.contains("exception") || lowered.contains("protect") || lowered.contains("allow")
                result.append(.heading(id: idx, text: text))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                let item = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                result.append(.bullet(id: idx, text: item, isException: inExceptions))
            } else {
                result.append(.note(id: idx, text: line))
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 9) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let title):
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                        .padding(.top, resultTopPadding(for: block.id))

                case .bullet(let lineIndex, let item, let isException):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: isException ? "checkmark.shield.fill" : "hand.raised.fill")
                            .font(.caption2)
                            .foregroundStyle(isException ? BulkheadPalette.gaugeEmerald : .red.opacity(0.85))
                        inlineMarkdownText(item)
                            .font(compact ? .caption : .subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let onRemoveBullet {
                            Spacer(minLength: 6)
                            Button {
                                onRemoveBullet(lineIndex)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove rule")
                        }
                    }

                case .note(_, let note):
                    inlineMarkdownText(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resultTopPadding(for id: Int) -> CGFloat {
        blocks.first?.id == id ? 0 : (compact ? 4 : 6)
    }

    private func inlineMarkdownText(_ raw: String) -> Text {
        if let attr = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attr)
        }
        return Text(raw)
    }
}
