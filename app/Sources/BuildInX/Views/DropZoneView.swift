import SwiftUI
import UniformTypeIdentifiers

struct DropZoneView: View {
    @Environment(AppState.self) private var state
    @State private var isHovering = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(state.videoURL == nil ? Theme.surface : Theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .strokeBorder(
                            isHovering ? Theme.accent : Theme.border,
                            style: StrokeStyle(
                                lineWidth: isHovering ? 1.5 : 1,
                                dash: state.videoURL == nil ? [5, 4] : []
                            )
                        )
                )
                .background(
                    isHovering
                    ? Theme.accentSoft.clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                    : nil
                )
            content
                .padding(Theme.p3)
                .allowsHitTesting(state.videoURL != nil)
        }
        .frame(height: Theme.size(180))
        .contentShape(RoundedRectangle(cornerRadius: Theme.radius))
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .dropDestination(for: URL.self) { urls, _ in
            if let url = urls.first(where: { isVideo($0) }) ?? urls.first {
                state.videoURL = url
                state.status = .idle
                return true
            }
            return false
        } isTargeted: { hovering in
            isHovering = hovering
        }
        .onTapGesture {
            if state.videoURL == nil { pickFile() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let url = state.videoURL {
            HStack(spacing: Theme.p3) {
                thumbnailOrIcon
                VStack(alignment: .leading, spacing: 6) {
                    Text("VIDEO")
                        .font(Theme.mono(10, .medium))
                        .tracking(1.5)
                        .foregroundStyle(Theme.textFaint)
                    Text(url.lastPathComponent)
                        .font(Theme.ui(15, .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    if let fileSize = fileSizeMB(url: url) {
                        Text(String(format: "%.1f MB", fileSize))
                            .font(Theme.mono(11))
                            .foregroundStyle(Theme.textDim)
                    }
                    Spacer().frame(height: 4)
                    HStack(spacing: 6) {
                        Button("Replace") { pickFile() }
                            .buttonStyle(.secondary)
                        Button("Clear") { state.reset() }
                            .buttonStyle(.danger)
                    }
                }
                Spacer()
            }
        } else {
            VStack(spacing: Theme.p2) {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(isHovering ? Theme.accent : Theme.textDim)
                Text("Drop a selfie video")
                    .font(Theme.ui(16, .medium))
                    .foregroundStyle(Theme.text)
                Text("MP4 or MOV. Or click to choose a file.")
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.textDim)
            }
        }
    }

    @ViewBuilder
    private var thumbnailOrIcon: some View {
        if let nsImage = state.thumbnail {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: Theme.size(90), height: Theme.size(140))
                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSm))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .strokeBorder(Theme.border)
                )
                .overlay(alignment: .bottomLeading) {
                    Image(systemName: "play.fill")
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(.black.opacity(0.6), in: Circle())
                        .padding(6)
                }
        } else {
            RoundedRectangle(cornerRadius: Theme.radiusSm)
                .fill(Theme.surfaceHi)
                .frame(width: Theme.size(90), height: Theme.size(140))
                .overlay {
                    Image(systemName: "video")
                        .font(.title2)
                        .foregroundStyle(Theme.accent)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .strokeBorder(Theme.border)
                )
        }
    }

    private func fileSizeMB(url: URL) -> Double? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard let bytes = attrs?[.size] as? UInt64 else { return nil }
        return Double(bytes) / 1_048_576
    }

    private func isVideo(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["mp4", "mov", "m4v", "qt"].contains(ext)
    }

    private func pickFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            state.videoURL = url
            state.status = .idle
        }
    }
}
