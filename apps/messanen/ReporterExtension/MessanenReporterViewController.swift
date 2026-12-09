// Native Messages.app "Report Messages" UI extension (IdentityLookupUI).
// Single-purpose, sender-first Spam reporter: enqueues the flagged sender + SMS into
// Messanen's shared Keychain Access Group (MessanenFilter honors it immediately on the
// next SMS; the main app drains it into CompiledPack + Policy Chat), and returns .none
// so iOS NEVER transmits any outbound SMS or network report.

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
    var sender: String = ""
    var previewBody: String = ""
    var hasPayload: Bool = false
    var blockSender: Bool = true
    var didSave: Bool = false
    var errorText: String?

    func load(from request: ILClassificationRequest) {
        errorText = nil
        didSave = false

        if let msgRequest = request as? ILMessageClassificationRequest {
            let valid = msgRequest.messageCommunications.compactMap { comm -> SMSMessage? in
                let s = (comm.sender ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let b = (comm.messageBody ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !s.isEmpty || !b.isEmpty else { return nil }
                return SMSMessage(sender: s, body: b)
            }
            if let latest = valid.last {
                sender = latest.sender
                previewBody = valid.map(\.body).filter { !$0.isEmpty }.joined(separator: "\n")
                hasPayload = true
            } else {
                sender = ""
                previewBody = ""
                hasPayload = false
            }
        } else if let callRequest = request as? ILCallClassificationRequest {
            if let latest = callRequest.callCommunications.last,
               let s = latest.sender?.trimmingCharacters(in: .whitespacesAndNewlines),
               !s.isEmpty
            {
                sender = s
                previewBody = ""
                hasPayload = true
            } else {
                sender = ""
                previewBody = ""
                hasPayload = false
            }
        } else {
            sender = ""
            previewBody = ""
            hasPayload = false
        }
    }

    func reportSpam() {
        guard hasPayload else { return }
        errorText = nil
        let report = PendingReport(
            sender: sender,
            body: previewBody,
            blockSender: blockSender && !sender.isEmpty
        )
        do {
            try SharedReportQueue.shared.enqueue(report)
            didSave = true
        } catch {
            errorText = error.localizedDescription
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
        extensionContext.isReadyForClassificationResponse = model.hasPayload
    }

    override func classificationResponse(for request: ILClassificationRequest) -> ILClassificationResponse {
        // If the user tapped the top-right checkmark directly, save in 1 tap.
        if !model.didSave && model.hasPayload {
            model.reportSpam()
        }
        // Always return .none so iOS sends ZERO outbound SMS or network reports.
        return ILClassificationResponse(action: .none)
    }
}

private struct ReporterSheetView: View {
    @Bindable var model: ReporterModel
    let onReadyChanged: (Bool) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                if !model.hasPayload {
                    ContentUnavailableView(
                        "No Message Selected",
                        systemImage: "hand.raised.slash",
                        description: Text("Select an unknown SMS in Messages to flag it in Messanen.")
                    )
                } else {
                    senderCard
                    if !model.sender.isEmpty {
                        blockSenderToggle
                    }
                    flagButton
                }

                if let errorText = model.errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            Color.red.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: BulkheadMetrics.compactPadding, style: .continuous)
                        )
                }

                if model.didSave {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(BulkheadPalette.gaugeEmerald)
                        Text(
                            model.blockSender && !model.sender.isEmpty
                                ? "Blocked \(model.sender) · tap checkmark to close"
                                : "Flagged as Spam · tap checkmark to close"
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
            onReadyChanged(model.hasPayload)
        }
        .onChange(of: model.hasPayload) { _, hasPayload in
            onReadyChanged(hasPayload)
        }
        .sensoryFeedback(.success, trigger: model.didSave)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Flag as Spam")
                    .font(.title3.weight(.bold))
                Text("On-device · 0 data sent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "shield.lefthalf.filled")
                .font(.title2)
                .foregroundStyle(.red)
        }
    }

    private var senderCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "person.crop.circle.badge.xmark")
                    .font(.headline)
                    .foregroundStyle(.red)
                Text(model.sender.isEmpty ? "Unknown Sender" : model.sender)
                    .font(.headline)
                    .lineLimit(1)
            }

            if !model.previewBody.isEmpty {
                Text(model.previewBody)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
        }
        .padding(BulkheadMetrics.compactPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: BulkheadMetrics.cardCornerRadius, style: .continuous)
        )
    }

    private var blockSenderToggle: some View {
        Toggle(isOn: $model.blockSender) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Block sender \(model.sender)")
                    .font(.subheadline.weight(.medium))
                Text("Silence all future SMS from this sender")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .tint(.red)
        .padding(.horizontal, BulkheadMetrics.compactPadding)
        .padding(.vertical, 10)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: BulkheadMetrics.compactPadding, style: .continuous)
        )
    }

    private var flagButton: some View {
        GlassEffectContainer {
            Button {
                model.reportSpam()
                onReadyChanged(true)
            } label: {
                Label(
                    model.didSave ? "Flagged as Spam" : "Block & Flag as Spam",
                    systemImage: model.didSave ? "checkmark.circle.fill" : "hand.raised.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .tint(model.didSave ? BulkheadPalette.gaugeEmerald : .red)
            .disabled(model.didSave)
        }
    }
}
