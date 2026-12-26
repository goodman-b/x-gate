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
        toastClearTask?.cancel()
        toastClearTask = nil
        fallbackShareURL = nil

        guard let url = URL(string: urlString), url.scheme == "http" || url.scheme == "https" else {
            isDownloading = false
            toastIsError = true
            toastMessage = "Download failed: Invalid video URL"
            scheduleToastClear(after: 3.2)
            return
        }

        let displayLabel = label.isEmpty ? "HD" : label
        isDownloading = true
        toastIsError = false
        toastMessage = "Downloading \(displayLabel) video…"

        do {
            let (tempURL, _) = try await URLSession.shared.download(from: url)
            let sanitizedHandle = Self.sanitized(handle)
            let sanitizedLabel = Self.sanitized(label.isEmpty ? "HD" : label)
            let filename = "XGate-\(sanitizedHandle)-\(tweetId)-\(sanitizedLabel).mp4"
            let destURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)

            try? FileManager.default.removeItem(at: destURL)
            try FileManager.default.moveItem(at: tempURL, to: destURL)

            if saveToPhotos {
                let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                if status == .authorized || status == .limited {
                    try await PHPhotoLibrary.shared().performChanges {
                        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: destURL)
                    }
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    toastMessage = "Saved \(displayLabel) video to Photos"
                    toastIsError = false
                    isDownloading = false
                    scheduleToastClear(after: 2.6)
                    try? FileManager.default.removeItem(at: destURL)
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