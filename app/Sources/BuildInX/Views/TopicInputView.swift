import SwiftUI

struct TopicInputView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var s = state
        ThemedCard {
            VStack(alignment: .leading, spacing: Theme.p3) {
                SectionHeader("Topic & voice settings")

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Topic")
                            .font(Theme.mono(10, .medium))
                            .tracking(1.2)
                            .foregroundStyle(Theme.textDim)
                        Text(state.transcript.isEmpty ? "required" : "optional · transcript covers it")
                            .font(Theme.mono(10))
                            .foregroundStyle(Theme.textFaint)
                    }
                    TextEditor(text: $s.topic)
                        .font(Theme.ui(13))
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: Theme.size(50), maxHeight: Theme.size(100))
                        .scrollContentBackground(.hidden)
                        .padding(Theme.p2)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.radiusSm)
                                .fill(Theme.surfaceHi)
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                                        .strokeBorder(Theme.border)
                                )
                        )
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Type")
                        .font(Theme.mono(10, .medium))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textDim)
                    TypePickerSegmented(selection: $s.type)
                    if state.type == .auto {
                        if let detected = state.detectedType {
                            Text("Auto detected → \(detected)")
                                .font(Theme.mono(10))
                                .foregroundStyle(Theme.accent)
                        } else {
                            Text("Auto: Claude reads the transcript and picks the preset")
                                .font(Theme.mono(10))
                                .foregroundStyle(Theme.textFaint)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Remarks · optional")
                        .font(Theme.mono(10, .medium))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textDim)
                    themedTextField(
                        text: $s.remarks,
                        placeholder: "e.g. punchier than usual, lean into the frustration"
                    )
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Links · optional, space or comma separated")
                        .font(Theme.mono(10, .medium))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textDim)
                    themedTextField(
                        text: $s.linksText,
                        placeholder: "https://… https://…"
                    )
                }

                HStack(spacing: Theme.p2) {
                    Spacer()
                    ModelPickerButton(selection: $s.model)
                    Button {
                        Task { await generate() }
                    } label: {
                        HStack(spacing: 6) {
                            if state.status == .captionsLoading {
                                ProgressView().controlSize(.small).tint(.white)
                            }
                            Text(state.captions == nil ? "Generate captions →" : "Regenerate →")
                        }
                    }
                    .buttonStyle(.primary)
                    .disabled(!state.canGenerate)
                }
            }
        }
    }

    @ViewBuilder
    private func themedTextField(text: Binding<String>, placeholder: String) -> some View {
        TextField("", text: text, prompt: Text(placeholder).foregroundStyle(Theme.textFaint))
            .textFieldStyle(.plain)
            .font(Theme.ui(13))
            .foregroundStyle(Theme.text)
            .padding(Theme.p2)
            .background(
                RoundedRectangle(cornerRadius: Theme.radiusSm)
                    .fill(Theme.surfaceHi)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.radiusSm)
                            .strokeBorder(Theme.border)
                    )
            )
    }

    @MainActor
    private func generate() async {
        guard let video = state.videoURL else { return }
        state.status = .captionsLoading
        do {
            let result = try await PythonRunner.shared.generateCaptions(
                video: video,
                type: state.type,
                topic: state.topic,
                transcript: state.transcript,
                links: state.links,
                remarks: state.remarks,
                model: state.model
            )
            state.captions = result.captions
            state.detectedType = result.detectedType
            state.lastCost = result.costUSD
            state.selectedIndex = nil
            state.editedCaption = ""
            state.status = .idle
        } catch {
            state.status = .error(error.localizedDescription)
        }
    }
}
