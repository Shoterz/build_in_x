import AppKit
import AVFoundation
import Foundation

enum VideoThumbnail {
    /// Extract the first-frame NSImage from a video URL. Returns nil on failure (no audio-only, corrupt file, etc).
    static func generate(from url: URL, maxDimension: CGFloat = 480) async -> NSImage? {
        await withCheckedContinuation { (cont: CheckedContinuation<NSImage?, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let asset = AVURLAsset(url: url)
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
                let time = CMTime(seconds: 0.1, preferredTimescale: 600)
                do {
                    let cgImage = try generator.copyCGImage(at: time, actualTime: nil)
                    let size = NSSize(width: cgImage.width, height: cgImage.height)
                    let nsImage = NSImage(cgImage: cgImage, size: size)
                    cont.resume(returning: nsImage)
                } catch {
                    cont.resume(returning: nil)
                }
            }
        }
    }
}
