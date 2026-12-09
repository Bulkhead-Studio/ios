// Native Messages.app "Report Messages" UI extension (IdentityLookupUI).
// Opens right inside Messages.app with the exact sender ID and full SMS text (zero Copy/Paste),
// saves user corrections to the shared App Group, retrains the pure-Swift classifier in <50 ms,
// and returns .none so iOS NEVER transmits any SMS or network report (0 data collection).

import BulkheadUI
import IdentityLookup
import IdentityLookupUI
import MessanenCore
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
private final class ReporterModel {
    var messages: [SMSMessage] = []
    var pinSender: Bool = true
    var currentDecision: FilterDecision?
    var savedVerdict: FilterAction?
    var errorText: String?

    var primaryMessage: SMSMessage {
        messages.last ?? SMSMessage(sender: "", body: "")
    }

    var combinedBody: String {
        messages.map(\.body).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    func load(from request: ILClassificationRequest) {
        errorText = nil
        savedVerdict = nil

        if let msgRequest = request as? ILMessageClassificationRequest {
            messages = msgRequest.messageCommunications.compactMap { comm in
                let sender = comm.sender ?? ""
                let body = comm.messageBody ?? ""
                guard !sender.isEmpty || !body.isEmpty else { return nil }
                return SMSMessage(sender: sender, body: body)
            }
        } else if let callRequest = request as? ILCallClassificationRequest {
            messages = callRequest.callCommunications.compactMap { comm in
                let sender = comm.sender ?? ""
                guard !sender.isEmpty else { return nil }
                return SMSMessage(sender: sender, body: "(Reported call from \(sender))")
            }
        } else {
            messages = []
        }
        evaluateCurrent()
    }

    func evaluateCurrent() {
        guard !messages.isEmpty else {
            currentDecision = nil
            return
        }
        let pack = SharedPackStore.loadReadOnly(appGroupID: AppConfig.appGroupID)
        let msg = SMSMessage(sender: primaryMessage.sender, body: combinedBody)
        currentDecision = FilterEvaluator(pack: pack).evaluate(msg)
    }

    func teach(desiredAction: FilterAction) {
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
        } catch {
            errorText = "App Group write blocked: \(error.localizedDescription)"
        }
    }
}

// INVARIANT: Do NOT add `@objc(MessanenReporterViewController)` without module prefix;
// Info.plist resolves `$(PRODUCT_MODULE_NAME).MessanenReporterViewController` via Swift's default ObjC name.
final class MessanenReporterViewController: ILClassificationUIExtensionViewController {
    private let model = ReporterModel()
    private var hostingController: UIHostingController<ReporterSheetView>?

    override func prepare(for classificationRequest: ILClassificationRequest) {
        // INVARIANT: iOS may invoke prepare(for:) either before OR after viewDidLoad().
        // Updating the @Observable model ensures SwiftUI refreshes regardless of lifecycle order.
        model.load(from: classificationRequest)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground

        let rootView = ReporterSheetView(
            model: model,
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
    @Bindable var model: ReporterModel
    let onReadyChanged: (Bool) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                if model.messages.isEmpty {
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

                if let errorText = model.errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let saved = model.savedVerdict {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(BulkheadPalette.gaugeEmerald)
                        Text(
                            saved == .junk
                                ? "Learned as Spam · tap checkmark above"
                                : "Learned as Allow · tap checkmark above"
                        )
                        .font(.subheadline.weight(.semibold))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        BulkheadPalette.gaugeEmerald.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: BulkheadMetrics.compactPadding, style: .continuous)
                    )
                }
            }
            .padding(16)
        }
        .onAppear {
            model.evaluateCurrent()
            onReadyChanged(true)
        }
        .sensoryFeedback(.success, trigger: model.savedVerdict)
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
                    model.primaryMessage.sender.isEmpty ? "Unknown Sender" : model.primaryMessage.sender,
                    systemImage: "person.crop.circle"
                )
                .font(.subheadline.weight(.semibold))
                Spacer()
                if model.messages.count > 1 {
                    Text("\(model.messages.count) msgs")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Text(model.combinedBody)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(6)
        }
        .padding(BulkheadMetrics.compactPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: BulkheadMetrics.cardCornerRadius, style: .continuous)
        )
    }

    @ViewBuilder
    private var verdictCard: some View {
        if let d = model.currentDecision {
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
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: BulkheadMetrics.compactPadding, style: .continuous)
            )
        }
    }

    private var teachActions: some View {
        VStack(spacing: BulkheadMetrics.glassGroupSpacing) {
            if !model.primaryMessage.sender.isEmpty {
                Toggle("Always pin sender (\(model.primaryMessage.sender))", isOn: $model.pinSender)
                    .font(.subheadline)
                    .padding(.horizontal, BulkheadMetrics.compactPadding)
                    .padding(.vertical, 10)
                    .background(
                        Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: BulkheadMetrics.compactPadding, style: .continuous)
                    )
            }

            GlassEffectContainer(spacing: BulkheadMetrics.glassGroupSpacing) {
                HStack(spacing: BulkheadMetrics.glassGroupSpacing) {
                    Button {
                        model.teach(desiredAction: .junk)
                        onReadyChanged(true)
                    } label: {
                        Label("Spam", systemImage: "hand.raised.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.red)

                    Button {
                        model.teach(desiredAction: .allow)
                        onReadyChanged(true)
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
}
