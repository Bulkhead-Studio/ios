// BulkheadTelemetryDeck — Reusable iOS 26/27 Liquid Glass telemetry card deck backed by native SwiftUI Gauge.
// INVARIANT: Sibling cards share one GlassEffectContainer(spacing:) + @Namespace, monospaced digits, and .numericText transitions.
// WHY: Gives Gram, Ballast, Tare, and future Bulkhead apps a tactile, first-party metric row synced 1:1 with BulkheadTelemetryDial.

import SwiftUI

/// Domain-agnostic telemetry metric descriptor for one tile in `BulkheadTelemetryDeck`.
public struct BulkheadTelemetryTileItem: Identifiable, Sendable {
    public let id: String
    public let badgeGlyph: String
    public let title: String
    public let primaryValue: String
    public let primaryNumeric: Double
    public let targetSuffix: String
    public let footerValue: String
    public let footerNumeric: Double
    public let progress: Double
    public let palette: BulkheadRingPalette
    public let accessibilityLabel: String
    public let accessibilityHint: String?

    public init(
        id: String,
        badgeGlyph: String,
        title: String,
        primaryValue: String,
        primaryNumeric: Double,
        targetSuffix: String,
        footerValue: String,
        footerNumeric: Double,
        progress: Double,
        palette: BulkheadRingPalette,
        accessibilityLabel: String,
        accessibilityHint: String? = nil
    ) {
        self.id = id
        self.badgeGlyph = badgeGlyph
        self.title = title
        self.primaryValue = primaryValue
        self.primaryNumeric = primaryNumeric
        self.targetSuffix = targetSuffix
        self.footerValue = footerValue
        self.footerNumeric = footerNumeric
        self.progress = progress
        self.palette = palette
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityHint = accessibilityHint
    }
}

/// Horizontal Liquid Glass telemetry deck pairing native `.accessoryLinearCapacity` gauges with interactive glass tiles.
@available(iOS 26.0, macOS 26.0, watchOS 26.0, *)
public struct BulkheadTelemetryDeck: View {
    public let items: [BulkheadTelemetryTileItem]
    public let spacing: CGFloat
    public let cornerRadius: CGFloat
    public let onTap: ((BulkheadTelemetryTileItem) -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var deckNS

    public init(
        items: [BulkheadTelemetryTileItem],
        spacing: CGFloat = 10,
        cornerRadius: CGFloat = BulkheadMetrics.cardCornerRadius,
        onTap: ((BulkheadTelemetryTileItem) -> Void)? = nil
    ) {
        self.items = items
        self.spacing = spacing
        self.cornerRadius = cornerRadius
        self.onTap = onTap
    }

    public var body: some View {
        GlassEffectContainer(spacing: spacing) {
            HStack(spacing: spacing) {
                ForEach(items) { item in
                    tile(for: item)
                }
            }
        }
    }

    @ViewBuilder
    private func tile(for item: BulkheadTelemetryTileItem) -> some View {
        let accent = item.palette.color(at: colorScheme == .dark ? 0.78 : 0.35)
        let sanitized = item.progress.isFinite ? max(0, item.progress) : 0
        let percent = Int((sanitized * 100).rounded())
        let isComplete = sanitized >= 1.0
        let clampedGauge = min(sanitized, 1.0)
        let tintStrength: Double = isComplete
            ? (colorScheme == .dark ? 0.16 : 0.12)
            : (colorScheme == .dark ? 0.06 : 0.05)

        let cardBody = VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(sanitized > 0 ? item.palette.color(at: 0.50) : item.palette.trackColor)
                        .frame(width: 18, height: 18)

                    Text(item.badgeGlyph)
                        .font(.system(size: 10, weight: .black, design: .rounded))
                        .foregroundStyle(
                            sanitized > 0
                                ? Color(red: 0.03, green: 0.05, blue: 0.08).opacity(0.86)
                                : accent
                        )
                }

                Spacer(minLength: 2)

                HStack(spacing: 2.5) {
                    if isComplete {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .black))
                            .symbolEffect(.bounce, value: isComplete)
                    }

                    Text("\(percent)%")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(percent)))
                }
                .foregroundStyle(accent)
                .lineLimit(1)
            }

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(item.primaryValue)
                    .font(.system(size: 21.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: item.primaryNumeric))
                    .foregroundStyle(.primary)

                if !item.targetSuffix.isEmpty {
                    Text(item.targetSuffix)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            Gauge(value: clampedGauge, in: 0...1) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinearCapacity)
            .tint(
                LinearGradient(
                    colors: [item.palette.startColor, item.palette.endColor],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .animation(.spring(duration: 0.45, bounce: 0.18), value: clampedGauge)

            HStack(spacing: 2) {
                Text(item.title)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 2)

                Text(item.footerValue)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: item.footerNumeric))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        .glassEffect(
            .regular.tint(item.palette.color(at: 0.55).opacity(tintStrength)).interactive(),
            in: .rect(cornerRadius: cornerRadius, style: .continuous)
        )

        if let onTap {
            Button {
                onTap(item)
            } label: {
                cardBody
            }
            .buttonStyle(.plain)
            .glassEffectID(item.id, in: deckNS)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(item.accessibilityLabel)
            .accessibilityHint(item.accessibilityHint ?? "")
        } else {
            cardBody
                .glassEffectID(item.id, in: deckNS)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.accessibilityLabel)
        }
    }
}
