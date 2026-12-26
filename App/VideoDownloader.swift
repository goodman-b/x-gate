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

    func downloadAndSave(urlString: String, tweetId: String, handle: String, label: String, saveToPhotos: Bool = true) async {
        guard !isDownloading else {
            toastIsError = false
            toastMessage = "Download already in progress…"
            scheduleToastClear(after: 2.0)
            return
        }
        toastClearTask?.cancel()
        toastClearTask = nil
        fallbackShareURL = nil

        guard let url = URL(string: urlString), url.scheme == "http" || url.scheme == "https" else {
            isDownloading = false
            toastIsError = true
            toastMessage = "Download failed (HTTP 0)"
            scheduleToastClear(after: 3.2)
            return
        }

        let displayLabel = label.isEmpty ? "HD" : label
        isDownloading = true
        toastIsError = false
        toastMessage = "Downloading \(displayLabel) video…"

        do {
            var request = URLRequest(url: url)
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")
            request.setValue("https://x.com/", forHTTPHeaderField: "Referer")
            let (tempURL, response) = try await URLSession.shared.download(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(statusCode) else {
                isDownloading = false
                toastIsError = true
                toastMessage = "Download failed (HTTP \(statusCode))"
                scheduleToastClear(after: 3.2)
                return
            }
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: tempURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            guard fileSize > 1024 else {
                isDownloading = false
                toastIsError = true
                toastMessage = "Download failed (HTTP \(statusCode))"
                scheduleToastClear(after: 3.2)
                return
            }
            let sanitizedHandle = Self.sanitized(handle)
            let sanitizedLabel = Self.sanitized(label.isEmpty ? "HD" : label)
            let filename = "XGate-\(sanitizedHandle)-\(tweetId)-\(sanitizedLabel)-\(UUID().uuidString.prefix(6)).mp4"
            let destURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)

            try? FileManager.default.removeItem(at: destURL)
            try FileManager.default.moveItem(at: tempURL, to: destURL)

            if saveToPhotos {
                let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                if status == .authorized || status == .limited {
                    do {
                        try await PHPhotoLibrary.shared().performChanges {
                            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: destURL)
                        }
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        toastMessage = "Saved \(displayLabel) video to Photos"
                        toastIsError = false
                        isDownloading = false
                        scheduleToastClear(after: 2.6)
                        try? FileManager.default.removeItem(at: destURL)
                    } catch {
                        fallbackShareURL = destURL
                        toastMessage = "Couldn't save directly — use Share Sheet"
                        toastIsError = false
                        isDownloading = false
                    }
                } else {
                    fallbackShareURL = destURL
                    toastMessage = "Photos access denied — choose Share"
                    toastIsError = false
                    isDownloading = false
                }
            } else {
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

    private func scheduleToastClear(after seconds: Double) {
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.toastMessage = nil
                self.toastIsError = false
            }
        }
    }

    private static func sanitized(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).drop(while: { $0 == "@" })
        let cleaned = String(trimmed.map { character -> Character in
            if character.isLetter || character.isNumber || character == "_" || character == "-" || character == "." {
                return character
            }
            return "-"
        })
        return cleaned.isEmpty ? "video" : cleaned
    }
}