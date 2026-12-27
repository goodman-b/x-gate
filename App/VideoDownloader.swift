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

    private func logVideo(decision: String, reason: String, tweetId: String, handle: String) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        TelemetryStore.shared.log(TelemetryEvent(
            ts: formatter.string(from: Date()),
            device: TelemetryStore.deviceModelIdentifier(),
            app_version: build.map { "\(version) (\($0))" } ?? version,
            surface: "video_download",
            tweet_id: tweetId,
            handle: handle,
            is_blue: 0, is_reply: 0, is_repost: 0, has_media: 1,
            snippet: "",
            decision: decision,
            engine: "video_downloader",
            score: 0,
            reason: reason,
            latency_ms: 0
        ), settings: FilterSettings())
    }

    func downloadAndSave(urlString: String, tweetId: String, handle: String, label: String, saveToPhotos: Bool = true) async {
        guard !isDownloading else { return }
        isDownloading = true
        defer { isDownloading = false }
        toastClearTask?.cancel()
        toastClearTask = nil
        clearFallbackShare()

        guard let url = URL(string: urlString), url.scheme?.lowercased() == "https",
              Self.isAllowedHost(url.host) else {
            toastIsError = true
            toastMessage = "Download blocked: only https://video.twimg.com URLs are allowed"
            logVideo(decision: "video_download_err", reason: "blocked: not an https twimg.com URL", tweetId: tweetId, handle: handle)
            scheduleToastClear(after: 3.2)
            return
        }
        guard !url.path.lowercased().hasSuffix(".m3u8") else {
            toastIsError = true
            toastMessage = "Live/HLS streams cannot be downloaded directly"
            logVideo(decision: "video_download_err", reason: "hls m3u8 not downloadable", tweetId: tweetId, handle: handle)
            scheduleToastClear(after: 3.2)
            return
        }

        let displayLabel = label.isEmpty ? "HD" : label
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
                toastIsError = true
                toastMessage = "Download failed (HTTP \(statusCode))"
                logVideo(decision: "video_download_err", reason: "HTTP \(statusCode)", tweetId: tweetId, handle: handle)
                scheduleToastClear(after: 3.2)
                return
            }
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: tempURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            guard fileSize > 1024, fileSize <= 200_000_000 else {
                toastIsError = true
                toastMessage = "Download failed (invalid file size)"
                logVideo(decision: "video_download_err", reason: "invalid file size \(fileSize)", tweetId: tweetId, handle: handle)
                scheduleToastClear(after: 3.2)
                return
            }
            let mimeOK = (http?.mimeType == "video/mp4")
            let magicOK = Self.hasMP4Magic(at: tempURL)
            guard mimeOK || magicOK else {
                toastIsError = true
                toastMessage = "Download failed (not an MP4 video)"
                logVideo(decision: "video_download_err", reason: "not an MP4 video", tweetId: tweetId, handle: handle)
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

            guard saveToPhotos else {
                clearFallbackShare()
                fallbackShareURL = destURL
                toastMessage = nil
                toastIsError = false
                logVideo(decision: "video_download_ok", reason: "downloaded to share sheet", tweetId: tweetId, handle: handle)
                return
            }

            // Download first, then check Photos: never abort empty-handed.
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                clearFallbackShare()
                fallbackShareURL = destURL
                toastMessage = "Saved to share sheet"
                toastIsError = false
                logVideo(decision: "video_download_err", reason: "photos permission \(status.rawValue) — saved to share sheet", tweetId: tweetId, handle: handle)
                scheduleToastClear(after: 3.2)
                return
            }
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
                logVideo(decision: "video_download_ok", reason: "saved to Photos", tweetId: tweetId, handle: handle)
                scheduleToastClear(after: 2.6)
                try? FileManager.default.removeItem(at: destURL)
            } catch {
                clearFallbackShare()
                fallbackShareURL = destURL
                toastMessage = "Saved to share sheet"
                toastIsError = false
                logVideo(decision: "video_download_err", reason: "photos save failed: \(error.localizedDescription) — saved to share sheet", tweetId: tweetId, handle: handle)
                scheduleToastClear(after: 3.2)
            }
        } catch {
            toastIsError = true
            toastMessage = "Download failed: \(error.localizedDescription)"
            logVideo(decision: "video_download_err", reason: error.localizedDescription, tweetId: tweetId, handle: handle)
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