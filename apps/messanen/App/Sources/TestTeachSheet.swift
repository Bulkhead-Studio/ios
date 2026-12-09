// Interactive Test & Teach sheet: runs the exact same FilterEvaluator used by the extension,
// uses native PasteButton (zero iOS "Allow Paste" popup), dismisses keyboard cleanly, and lets
// the user flip any wrong classification in 1 tap (<50 ms local retrain).

import BulkheadUI
import MessanenCore
import SwiftUI

struct TestTeachSheet: View {
    @Bindable var store: MessanenStore
    @Environment(\.dismiss) private var dismiss

    private enum Field: Hashable {
        case sender
        case body
    }

    @FocusState private var focusedField: Field?
    @State private var sender: String = ""
    @State private var messageBody: String = ""
    @State private var pinSender: Bool = true
    @State private var decision: FilterDecision?

    private let presets: [(label: String, sender: String, body: String)] = [
        ("Cello (Legit)", "Cello", "הכי כיף לחנות עם Cello ולדלג על עמדת התשלום. https://cellopark.co.il/p/fbbVMA"),
        ("CLALIT (Legit)", "CLALIT", "שלום, בוטל לך התור לעור ביום ג, 15/12/26 בשעה 08:10. https://clalit.co.il/t/1"),
        ("EhzreyMa4s (Spam)", "EhzreyMa4s", "החזרי מס ממוצע החזרים בסך 11,280 ש״ח! בדיקת זכאות https://bit.ly/tax"),
        ("Loan (Spam)", "1785496", "הלוואת סוף שנה בריבית בנקאית! הכסף בחשבון תוך יום עסקים!"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Sender (e.g. Cello, EhzreyMa4s, +972...)", text: $sender)
                        .focused($focusedField, equals: .sender)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .onSubmit { focusedField = .body }

                    TextEditor(text: $messageBody)
                        .focused($focusedField, equals: .body)
                        .frame(minHeight: 110)

                    HStack(spacing: 10) {
                        // System-blessed PasteButton: zero iOS "Allow Paste" permission popup.
                        PasteButton(payloadType: String.self) { items in
                            guard let raw = items.first,
                                  let parsed = SharedPackStore.parseClipboardSMS(raw)
                            else { return }
                            if !parsed.sender.isEmpty { sender = parsed.sender }
                            messageBody = parsed.body
                            focusedField = nil
                            runEval()
                        }
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)

                        Spacer()

                        if !sender.isEmpty || !messageBody.isEmpty {
                            Button("Clear", role: .destructive) {
                                sender = ""
                                messageBody = ""
                                decision = nil
                                focusedField = nil
                            }
                            .font(.caption.weight(.medium))
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(presets, id: \.label) { preset in
                                Button(preset.label) {
                                    focusedField = nil
                                    sender = preset.sender
                                    messageBody = preset.body
                                    runEval()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                } header: {
                    Text("Sample SMS")
                }

                if let d = decision {
                    Section("On-Device Verdict") {
                        HStack {
                            Label(
                                d.action == .junk ? "Spam (0 Notification)" : "Allow (Inbox)",
                                systemImage: d.action == .junk ? "hand.raised.fill" : "checkmark.shield.fill"
                            )
                            .font(.headline)
                            .foregroundStyle(d.action == .junk ? .red : BulkheadPalette.gaugeEmerald)
                            Spacer()
                            Text(String(format: "%.2f ms", d.latencyMs))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        LabeledContent("Reason", value: d.reason)
                        LabeledContent("Spam Score", value: String(format: "%.0f%%", d.spamProbability * 100))

                        Toggle("Also pin sender override", isOn: $pinSender)

                        let flipTo: FilterAction = (d.action == .junk) ? .allow : .junk
                        Button {
                            focusedField = nil
                            store.recordFeedback(
                                sender: sender,
                                body: messageBody,
                                desiredAction: flipTo,
                                pinSender: pinSender && !sender.trimmingCharacters(in: .whitespaces).isEmpty
                            )
                            runEval()
                        } label: {
                            Label(
                                flipTo == .allow ? "Wrong -> Teach Allow" : "Wrong -> Teach Spam",
                                systemImage: flipTo == .allow ? "checkmark.circle" : "xmark.octagon"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(flipTo == .allow ? BulkheadPalette.gaugeEmerald : .red)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Test & Teach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        focusedField = nil
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Evaluate") {
                        focusedField = nil
                        runEval()
                    }
                    .disabled(messageBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        focusedField = nil
                    } label: {
                        Label("Done", systemImage: "keyboard.chevron.compact.down")
                            .labelStyle(.titleAndIcon)
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .onChange(of: sender) { _, _ in runEvalIfNonEmpty() }
            .onChange(of: messageBody) { _, _ in runEvalIfNonEmpty() }
        }
    }

    private func runEvalIfNonEmpty() {
        if !messageBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            runEval()
        } else {
            decision = nil
        }
    }

    private func runEval() {
        decision = store.evaluate(SMSMessage(sender: sender, body: messageBody))
    }
}
