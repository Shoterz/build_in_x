import SwiftUI

struct TranscriptView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var s = state
        ThemedCard {
            VStack(alignment: .leading, spacing: Theme.p2) {
                SectionHeader("Transcript") {
                    Button {
                        Task { await transcribe() }
                    } label: {
                        HStack(spacing: 6) {
                            if state.status == .transcribing {
                                ProgressView().controlSize(.small).tint(Theme.text)
                            }
                            Text(state.transcript.isEmpty ? "Transcribe" : "Re-transcribe")
                        }
                    }
                    .buttonStyle(.secondary)
                    .disabled(state.videoURL == nil || state.status.isWorking)
                }
                if state.transcript.isEmpty {
                    Text("Hit transcribe to run mlx-whisper on the clip. Edit any mishears below before generating captions.")
                        .font(Theme.ui(12))
                        .foregroundStyle(Theme.textDim)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                } else {
                    TextEditor(text: $s.transcript)
                        .font(Theme.ui(13))
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: Theme.size(90), maxHeight: Theme.size(240))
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
            }
        }
    }

    @MainActor
    private func transcribe() async {
        guard let url = state.videoURL else { return }
        state.status = .transcribing
        do {
            let result = try await PythonRunner.shared.transcribe(video: url)
            state.transcript = result.transcriptText
            state.status = .idle
        } catch {
            state.status = .error(error.localizedDescription)
        }
    }
}
