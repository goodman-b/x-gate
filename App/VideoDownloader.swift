import Foundation
import Photos
import SwiftUI
import UIKit

@MainActor
final class VideoDownloader: ObservableObject {
    @Published var isDownloading: Bool = false
    @Published var toastMessage: String? = nil
    @Published var toastIsError: Bool = false
    @Published var fallbackShareURL: URL? = nil

    private var toastClearTask: Task<Void, Never>?
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config, delegate: RedirectGuardDelegate.shared, delegateQueue: nil)
    }()

    func downloadAndSave(urlString: String, tweetId: String, handle: String, label: String, saveToPhotos: Bool = true) async {
        guard !isDownloading else {
            // Busy-guard: do not cancel active toast-clear or overwrite Downloading…
            return
        }
        toastClearTask?.cancel()
        toastClearTask = nil
        clearFallbackShare()

        guard let url = URL(string: urlString), url.scheme?.lowercased() == "https",
              Self.isAllowedHost(url.host) else {
            isDownloading = false
            toastIsError = true
            toastMessage = "Download blocked: only https://video.twimg.com URLs are allowed"
            scheduleToastClear(after: 3.2)
            return
        }
        guard !url.path.lowercased().hasSuffix(".m3u8") else {
            isDownloading = false
            toastIsError = true
            toastMessage = "Live/HLS streams cannot be downloaded directly"
            scheduleToastClear(after: 3.2)
            return
        }

        // Pre-download Photos check for large files.
        if saveToPhotos {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                isDownloading = false
                toastIsError = true
                toastMessage = "Photos access denied — choose Share"
                scheduleToastClear(after: 3.2)
                return
            }
        }

        let displayLabel = label.isEmpty ? "HD" : label
        isDownloading = true
        toastIsError = false
        toastMessage = "Downloading \(displayLabel) video…"

        do {
            var request = URLRequest(url: url)
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")
            request.setValue("https://x.com/", forHTTPHeaderField: "Referer")
            let (tempURL, response) = try await session.download(for: request)
            defer { try? FileManager.default.removeItem(at: tempURL) }
            let http = response as? HTTPURLResponse
            let statusCode = http?.statusCode ?? 0
            guard (200..<300).contains(statusCode) else {
                isDownloading = false
                toastIsError = true
                toastMessage = "Download failed (HTTP \(statusCode))"
                scheduleToastClear(after: 3.2)
                return
            }
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: tempURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            guard fileSize > 1024, fileSize <= 200_000_000 else {
                isDownloading = false
                toastIsError = true
                toastMessage = "Download failed (invalid file size)"
                scheduleToastClear(after: 3.2)
                return
            }
            let mimeOK = (http?.mimeType == "video/mp4")
            let magicOK = Self.hasMP4Magic(at: tempURL)
            guard mimeOK || magicOK else {
                isDownloading = false
                toastIsError = true
                toastMessage = "Download failed (not an MP4 video)"
                scheduleToastClear(after: 3.2)
                return
            }
            let sanitizedHandle = Self.sanitized(handle)
            let sanitizedTweetId = Self.sanitized(tweetId)
            let sanitizedLabel = Self.sanitized(label.isEmpty ? "HD" : label)
            let filename = "XGate-\(sanitizedHandle)-\(sanitizedTweetId)-\(sanitizedLabel)-\(UUID().uuidString.prefix(6)).mp4"
            let destURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try? FileManager.default.removeItem(at: destURL)
            try FileManager.default.moveItem(at: tempURL, to: destURL)
            // tempURL no longer exists after move; defer remove is harmless no-op.

            if saveToPhotos {
                do {
                    var created = false
                    try await PHPhotoLibrary.shared().performChanges {
                        created = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: destURL) != nil
                    }
                    guard created else {
                        throw NSError(domain: "VideoDownloader", code: -1, userInfo: [NSLocalizedDescriptionKey: "Could not create Photos asset request"])
                    }
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    toastMessage = "Saved \(displayLabel) video to Photos"
                    toastIsError = false
                    isDownloading = false
                    scheduleToastClear(after: 2.6)
                    try? FileManager.default.removeItem(at: destURL)
                } catch {
                    clearFallbackShare()
                    fallbackShareURL = destURL
                    toastMessage = "Couldn\u{2019}t save directly \u{2014} use Share Sheet"
                    toastIsError = true
                    isDownloading = false
                    scheduleToastClear(after: 3.2)
                }
            } else {
                clearFallbackShare()
                fallbackShareURL = destURL
                toastMessage = nil
                toastIsError = false
                isDownloading = false
            }
        } catch {
            isDownloading = false
            toastIsError = true
            toastMessage = "Download failed: \(error.localizedDescription)"
            scheduleToastClear(after: 3.2)
        }
    }

    func clearFallbackShare() {
        if let url = fallbackShareURL {
            try? FileManager.default.removeItem(at: url)
        }
        fallbackShareURL = nil
    }

    private func scheduleToastClear(after seconds: Double) {
        // Busy-guard: never clear an in-progress Downloading toast.
        guard !isDownloading else { return }
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard !self.isDownloading else { return }
                self.toastMessage = nil
                self.toastIsError = false
            }
        }
    }

    nonisolated static func isAllowedHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "video.twimg.com" || host.hasSuffix(".video.twimg.com")
    }

    nonisolated private static func hasMP4Magic(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: 4)
            let bytes = try handle.read(upToCount: 4) ?? Data()
            return bytes == Data([0x66, 0x74, 0x79, 0x70]) // "ftyp"
        } catch { return false }
    }

    nonisolated static func sanitized(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).drop(while: { $0 == "@" })
        var cleaned = ""
        var lastWasDash = false
        for character in trimmed {
            if character.isLetter || character.isNumber || character == "_" {
                cleaned.append(character)
                lastWasDash = false
            } else if character == "-" {
                if !lastWasDash && !cleaned.isEmpty {
                    cleaned.append("-")
                }
                lastWasDash = true
            } else {
                if !lastWasDash && !cleaned.isEmpty {
                    cleaned.append("-")
                }
                lastWasDash = true
            }
        }
        while cleaned.last == "-" { cleaned.removeLast() }
        return cleaned.isEmpty ? "video" : cleaned
    }
}

private final class RedirectGuardDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = RedirectGuardDelegate()
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme?.lowercased() == "https", VideoDownloader.isAllowedHost(url.host) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
