import Foundation
import Observation

enum PresetType: String, CaseIterable, Identifiable {
    case auto, workflow, tool, book, technews, perspective
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: "Auto"
        case .workflow: "Workflow"
        case .tool: "Tool"
        case .book: "Book"
        case .technews: "Tech news"
        case .perspective: "Perspective"
        }
    }
}

enum ModelChoice: String, CaseIterable, Identifiable {
    case sonnet, haiku
    var id: String { rawValue }
    var label: String {
        switch self {
        case .sonnet: "Sonnet"
        case .haiku: "Haiku"
        }
    }
    var subtitle: String {
        switch self {
        case .sonnet: "Sharper, ~60-120s"
        case .haiku: "Faster, ~30-60s"
        }
    }
}

enum AppStatus: Equatable {
    case idle
    case transcribing
    case captionsLoading
    case posting
    case posted(url: String?)
    case error(String)

    var label: String {
        switch self {
        case .idle: "Ready"
        case .transcribing: "Transcribing video…"
        case .captionsLoading: "Generating captions…"
        case .posting: "Posting to X…"
        case .posted(let url): url.map { "Posted: \($0)" } ?? "Posted."
        case .error(let m): "Error: \(m)"
        }
    }

    var isWorking: Bool {
        switch self {
        case .transcribing, .captionsLoading, .posting: true
        default: false
        }
    }
}

import AppKit

@Observable
final class AppState {
    var videoURL: URL? {
        didSet {
            guard videoURL != oldValue else { return }
            thumbnail = nil
            if let url = videoURL {
                Task { @MainActor in
                    self.thumbnail = await VideoThumbnail.generate(from: url)
                }
            }
        }
    }
    var thumbnail: NSImage?
    var transcript: String = ""
    var topic: String = ""
    var type: PresetType = .auto
    var model: ModelChoice = .sonnet
    var detectedType: String?
    var remarks: String = ""
    var linksText: String = ""
    var captions: [String]?
    var selectedIndex: Int?
    var editedCaption: String = ""
    var status: AppStatus = .idle
    var lastCost: Double?

    var links: [String] {
        // Decode percent-encoding so '%20' (encoded space) becomes a real separator
        // and embedded list-number garbage like "%208%20-%20" gets stripped.
        let decoded = linksText.removingPercentEncoding ?? linksText
        return decoded
            .split(whereSeparator: { $0.isWhitespace || $0 == "," })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .compactMap { Self.cleanURL($0) }
    }

    /// Extract a clean http(s) URL from a token. Strips trailing punctuation,
    /// numbers stuck on by formatting (e.g. "https://...repo8-" → "https://...repo").
    private static func cleanURL(_ s: String) -> String? {
        guard let range = s.range(of: #"https?://[^\s,]+"#, options: .regularExpression) else { return nil }
        var url = String(s[range])
        let trimChars = CharacterSet(charactersIn: ".,;:)]}>\"'")
        while let last = url.unicodeScalars.last, trimChars.contains(last) {
            url.removeLast()
        }
        return url.isEmpty ? nil : url
    }

    var canGenerate: Bool {
        guard videoURL != nil, !status.isWorking else { return false }
        let hasTopic = !topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasTranscript = !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasTopic || hasTranscript
    }

    var canPost: Bool {
        videoURL != nil &&
        selectedIndex != nil &&
        !editedCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !status.isWorking
    }

    func reset(keepingVideo: Bool = false) {
        if !keepingVideo {
            videoURL = nil
            thumbnail = nil
        }
        transcript = ""
        topic = ""
        remarks = ""
        linksText = ""
        captions = nil
        detectedType = nil
        selectedIndex = nil
        editedCaption = ""
        status = .idle
        lastCost = nil
    }
}
