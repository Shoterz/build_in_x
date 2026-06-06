import SwiftUI

struct CaptionListView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        ThemedCard {
            VStack(alignment: .leading, spacing: Theme.p3) {
                SectionHeader("Caption options") {
                    if let cost = state.lastCost {
                        Text(String(format: "$%.4f", cost))
                            .font(Theme.mono(10))
                            .foregroundStyle(Theme.textFaint)
                    }
                }
                if let captions = state.captions {
                    VStack(spacing: Theme.p2) {
                        ForEach(Array(captions.enumerated()), id: \.offset) { idx, text in
                            CaptionCardView(index: idx, text: text)
                        }
                    }
                }
                if state.selectedIndex != nil {
                    Divider().background(Theme.border)
                    EditAndPostView()
                }
            }
        }
    }
}

struct CaptionCardView: View {
    @Environment(AppState.self) private var state
    @State private var isHovering = false
    let index: Int
    let text: String

    private var isSelected: Bool { state.selectedIndex == index }
    private var angleLabel: String {
        switch index {
        case 0: "One-liner"
        case 1: "Setup → payoff"
        case 2: "Walk-through"
        default: "Option \(index + 1)"
        }
    }

    private var fillColor: Color {
        if isSelected { return Theme.accentSoft }
        if isHovering { return Theme.surfaceHover }
        return Theme.surfaceHi
    }

    private var strokeColor: Color {
        if isSelected { return Theme.accent }
        if isHovering { return Theme.borderStrong }
        return Theme.border
    }

    var body: some View {
        let headerColor: Color = isSelected ? Theme.accent : Theme.textFaint
        let strokeWidth: CGFloat = isSelected ? 1.5 : 1
        let scale: CGFloat = (isHovering && !isSelected) ? 1.005 : 1.0

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("0\(index + 1) · \(angleLabel)".uppercased())
                    .font(Theme.mono(10, .medium))
                    .tracking(1.2)
                    .foregroundStyle(headerColor)
                Spacer()
                Text("\(text.count) chars")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.textFaint)
            }
            Text(text)
                .font(Theme.ui(14))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.p3)
        .background(
            RoundedRectangle(cornerRadius: Theme.radiusSm)
                .fill(fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .strokeBorder(strokeColor, lineWidth: strokeWidth)
                )
        )
        .scaleEffect(scale)
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.easeOut(duration: 0.12), value: isSelected)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture {
            state.selectedIndex = index
            state.editedCaption = text
        }
    }
}

struct EditAndPostView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var s = state
        VStack(alignment: .leading, spacing: Theme.p2) {
            SectionHeader("Edit before posting")
            TextEditor(text: $s.editedCaption)
                .font(Theme.ui(13))
                .foregroundStyle(Theme.text)
                .frame(minHeight: Theme.size(100), maxHeight: Theme.size(200))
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
            HStack {
                Text("\(state.editedCaption.count) chars")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.textFaint)
                Spacer()
                Button("Dry run") { Task { await runPost(dryRun: true) } }
                    .buttonStyle(.secondary)
                    .disabled(!state.canPost)
                Button {
                    Task { await runPost(dryRun: false) }
                } label: {
                    HStack(spacing: 6) {
                        if state.status == .posting {
                            ProgressView().controlSize(.small).tint(.white)
                        }
                        Text("Post to X →")
                    }
                }
                .buttonStyle(.primary)
                .disabled(!state.canPost)
            }
        }
    }

    @MainActor
    private func runPost(dryRun: Bool) async {
        guard let video = state.videoURL else { return }
        state.status = .posting
        do {
            let result = try await PythonRunner.shared.postVideo(
                video: video,
                caption: state.editedCaption,
                dryRun: dryRun
            )
            state.status = .posted(url: result.statusURL)
        } catch {
            state.status = .error(error.localizedDescription)
        }
    }
}
