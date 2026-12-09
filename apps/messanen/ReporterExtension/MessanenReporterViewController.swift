// Native Messages.app "Report Messages" UI extension (IdentityLookupUI).
// Opens right inside Messages.app with the exact sender ID and full SMS text (zero Copy/Paste),
// saves user corrections to the shared App Group, retrains the pure-Swift classifier in <50 ms,
// and returns .none so iOS NEVER transmits any SMS or network report (0 data collection).

import BulkheadUI
import IdentityLookup
import IdentityLookupUI
import MessanenCore
import SwiftUI
import UIKit

@objc(MessanenReporterViewController)
final class MessanenReporterViewController: ILClassificationUIExtensionViewController {
    private var hostingController: UIHostingController<ReporterSheetView>?
    private var incomingMessages: [SMSMessage] = []

    override func prepare(for classificationRequest: ILClassificationRequest) {
        if let msgRequest = classificationRequest as? ILMessageClassificationRequest {
            incomingMessages = msgRequest.messageCommunications.compactMap { comm in
                let sender = comm.sender ?? ""
                let body = comm.messageBody ?? ""
                guard !sender.isEmpty || !body.isEmpty else { return nil }
                return SMSMessage(sender: sender, body: body)
            }
        } else {
            incomingMessages = []
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground

        let rootView = ReporterSheetView(
            messages: incomingMessages,
            onReadyChanged: { [weak self] ready in
                self?.extensionContext.isReadyForClassificationResponse = ready
            }
        )
        let host = UIHostingController(rootView: rootView)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)
        hostingController = host
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        extensionContext.isReadyForClassificationResponse = true
    }

    override func classificationResponse(for request: ILClassificationRequest) -> ILClassificationResponse {
        // Always return .none so iOS sends ZERO outbound SMS or network reports.
        // Local learning was already persisted atomically to the shared App Group.
        ILClassificationResponse(action: .none)
    }
}

private struct ReporterSheetView: View {
    let messages: [SMSMessage]
    let onReadyChanged: (Bool) -> Void

    @State private var pinSender: Bool = true
    @State private var currentDecision: FilterDecision?
    @State private var savedVerdict: FilterAction?
    @State private var errorText: String?

    private var primaryMessage: SMSMessage {
        if let last = messages.last {
            return last
        }
        return SMSMessage(sender: "", body: "")
    }

    private var combinedBody: String {
        messages.map(\.body).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                if messages.isEmpty {
                    ContentUnavailableView(
                        "No SMS Selected",
                        systemImage: "message.badge.waveform",
                        description: Text("Select an SMS in Messages to teach Messanen.")
                    )
                } else {
                    messagePreviewCard
                    verdictCard
                    teachActions
                }

                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let saved = savedVerdict {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(BulkheadPalette.gaugeEmerald)
                        Text(
                            saved == .junk
                                ? "Learned as Spam · tap Done above"
                                : "Learned as Allow · tap Done above"
                        )
                        .font(.subheadline.weight(.semibold))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(BulkheadPalette.gaugeEmerald.opacity(0.14), in: RoundedRectangle(cornerRadius: BulkheadMetrics.compactPadding, style: .continuous))
                }
            }
            .padding(16)
        }
        .onAppear {
            evaluateCurrent()
            onReadyChanged(true)
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Teach Messanen")
                    .font(.title3.weight(.bold))
                Text("On-device · 0 data sent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
        }
    }

    private var messagePreviewCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    primaryMessage.sender.isEmpty ? "Unknown Sender" : primaryMessage.sender,
                    systemImage: "person.crop.circle"
                )
                .font(.subheadline.weight(.semibold))
                Spacer()
                if messages.count > 1 {
                    Text("\(messages.count) msgs")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Text(combinedBody)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(6)
        }
        .padding(BulkheadMetrics.compactPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: BulkheadMetrics.cardCornerRadius, style: .continuous))
    }

    @ViewBuilder
    private var verdictCard: some View {
        if let d = currentDecision {
            HStack {
                Label(
                    d.action == .junk ? "Currently: Spam" : "Currently: Allow",
                    systemImage: d.action == .junk ? "hand.raised.fill" : "checkmark.shield.fill"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(d.action == .junk ? .red : BulkheadPalette.gaugeEmerald)

                Spacer()

                Text(String(format: "%.0f%% · %.1f ms", d.spamProbability * 100, d.latencyMs))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, BulkheadMetrics.compactPadding)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: BulkheadMetrics.compactPadding, style: .continuous))
        }
    }

    private var teachActions: some View {
        VStack(spacing: BulkheadMetrics.glassGroupSpacing) {
            if !primaryMessage.sender.isEmpty {
                Toggle("Always pin sender (\(primaryMessage.sender))", isOn: $pinSender)
                    .font(.subheadline)
                    .padding(.horizontal, BulkheadMetrics.compactPadding)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: BulkheadMetrics.compactPadding, style: .continuous))
            }

            GlassEffectContainer(spacing: BulkheadMetrics.glassGroupSpacing) {
                HStack(spacing: BulkheadMetrics.glassGroupSpacing) {
                    Button {
                        teach(desiredAction: .junk)
                    } label: {
                        Label("Spam", systemImage: "hand.raised.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.red)

                    Button {
                        teach(desiredAction: .allow)
                    } label: {
                        Label("Allow", systemImage: "checkmark.shield.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(BulkheadPalette.gaugeEmerald)
                }
            }
        }
    }

    private func evaluateCurrent() {
        let pack = SharedPackStore.loadReadOnly(appGroupID: AppConfig.appGroupID)
        let msg = SMSMessage(sender: primaryMessage.sender, body: combinedBody)
        currentDecision = FilterEvaluator(pack: pack).evaluate(msg)
    }

    private func teach(desiredAction: FilterAction) {
        errorText = nil
        var pack = SharedPackStore.loadReadOnly(appGroupID: AppConfig.appGroupID)
        for msg in messages {
            let record = FeedbackRecord(
                sender: msg.sender,
                body: msg.body,
                desiredAction: desiredAction,
                pinSender: pinSender && !msg.sender.isEmpty
            )
            pack = FeedbackEngine.applyFeedback(record, to: pack)
        }
        do {
            try SharedPackStore.save(pack, appGroupID: AppConfig.appGroupID)
            savedVerdict = desiredAction
            evaluateCurrent()
            onReadyChanged(true)
        } catch {
            errorText = "App Group write blocked: \(error.localizedDescription)"
        }
    }
}
