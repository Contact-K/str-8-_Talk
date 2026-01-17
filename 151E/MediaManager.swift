import Foundation
import UIKit
import AVFoundation
import Combine

// MARK: - Media Manager

@MainActor
class MediaManager: ObservableObject {
    static let shared = MediaManager()

    // MARK: - Configuration

    private let cacheDirectoryName = "MediaCache"
    private let maxCacheSize: Int64 = 500 * 1024 * 1024 // 500MB

    // Compression settings
    private let thumbnailMaxSize: Int = 100_000       // 100KB
    private let bleMaxSize: Int = 200_000             // 200KB
    private let thumbnailMaxDimension: CGFloat = 400
    private let compressedMaxDimension: CGFloat = 800

    // MARK: - Published Properties

    @Published var currentTransfers: [UUID: MediaTransferProgress] = [:]

    // MARK: - Computed Properties

    private var cacheDirectory: URL {
        let paths = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        let cacheDir = paths[0].appendingPathComponent(cacheDirectoryName)

        if !FileManager.default.fileExists(atPath: cacheDir.path) {
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        }

        return cacheDir
    }

    // MARK: - Image Compression

    /// Compress image for BLE transfer (max 200KB)
    func compressImageForBLE(_ image: UIImage) -> Data? {
        return compressImage(image, maxSize: bleMaxSize, maxDimension: compressedMaxDimension)
    }

    /// Generate thumbnail for preview (max 100KB)
    func generateThumbnail(from image: UIImage) -> Data? {
        return compressImage(image, maxSize: thumbnailMaxSize, maxDimension: thumbnailMaxDimension)
    }

    /// Compress image with specified constraints
    func compressImage(_ image: UIImage, maxSize: Int, maxDimension: CGFloat) -> Data? {
        var currentImage = image

        // Resize if needed
        if max(image.size.width, image.size.height) > maxDimension {
            currentImage = resizeImage(image, maxDimension: maxDimension) ?? image
        }

        // Try different quality levels
        let qualityLevels: [CGFloat] = [0.8, 0.6, 0.4, 0.3, 0.2, 0.1]

        for quality in qualityLevels {
            if let data = currentImage.jpegData(compressionQuality: quality),
               data.count <= maxSize {
                return data
            }
        }

        // If still too large, resize further
        let smallerImage = resizeImage(currentImage, maxDimension: maxDimension * 0.5)
        return smallerImage?.jpegData(compressionQuality: 0.3)
    }

    /// Resize image to fit within max dimension
    private func resizeImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage? {
        let size = image.size
        let ratio = min(maxDimension / size.width, maxDimension / size.height)

        if ratio >= 1 { return image }

        let newSize = CGSize(width: size.width * ratio, height: size.height * ratio)

        UIGraphicsBeginImageContextWithOptions(newSize, false, 1.0)
        image.draw(in: CGRect(origin: .zero, size: newSize))
        let resizedImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        return resizedImage
    }

    // MARK: - Video Thumbnail

    /// Generate thumbnail from video URL
    func generateThumbnail(from videoURL: URL) -> UIImage? {
        let asset = AVAsset(url: videoURL)
        let imageGenerator = AVAssetImageGenerator(asset: asset)
        imageGenerator.appliesPreferredTrackTransform = true

        let time = CMTime(seconds: 1, preferredTimescale: 60)

        do {
            let cgImage = try imageGenerator.copyCGImage(at: time, actualTime: nil)
            return UIImage(cgImage: cgImage)
        } catch {
            print("Failed to generate video thumbnail: \(error)")
            return nil
        }
    }

    /// Get video duration
    func getVideoDuration(from url: URL) -> TimeInterval? {
        let asset = AVAsset(url: url)
        return CMTimeGetSeconds(asset.duration)
    }

    /// Get video dimensions
    func getVideoDimensions(from url: URL) -> CGSize? {
        let asset = AVAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first else { return nil }
        return track.naturalSize.applying(track.preferredTransform)
    }

    // MARK: - Cache Management

    /// Save data to cache
    func saveToCache(_ data: Data, mediaID: UUID) -> URL? {
        let fileURL = cacheDirectory.appendingPathComponent(mediaID.uuidString)

        do {
            try data.write(to: fileURL)
            return fileURL
        } catch {
            print("Failed to save to cache: \(error)")
            return nil
        }
    }

    /// Save video to cache (copy from temp)
    func saveVideoToCache(from sourceURL: URL, mediaID: UUID) -> URL? {
        let fileExtension = sourceURL.pathExtension
        let fileURL = cacheDirectory.appendingPathComponent("\(mediaID.uuidString).\(fileExtension)")

        do {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: fileURL)
            return fileURL
        } catch {
            print("Failed to save video to cache: \(error)")
            return nil
        }
    }

    /// Load data from cache
    func loadFromCache(_ mediaID: UUID) -> Data? {
        let fileURL = cacheDirectory.appendingPathComponent(mediaID.uuidString)

        if FileManager.default.fileExists(atPath: fileURL.path) {
            return try? Data(contentsOf: fileURL)
        }

        // Try with common extensions
        let extensions = ["mp4", "mov", "jpg", "jpeg", "png"]
        for ext in extensions {
            let urlWithExt = cacheDirectory.appendingPathComponent("\(mediaID.uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: urlWithExt.path) {
                return try? Data(contentsOf: urlWithExt)
            }
        }

        return nil
    }

    /// Get cached file URL
    func getCachedFileURL(_ mediaID: UUID) -> URL? {
        let fileURL = cacheDirectory.appendingPathComponent(mediaID.uuidString)

        if FileManager.default.fileExists(atPath: fileURL.path) {
            return fileURL
        }

        // Try with common extensions
        let extensions = ["mp4", "mov", "jpg", "jpeg", "png"]
        for ext in extensions {
            let urlWithExt = cacheDirectory.appendingPathComponent("\(mediaID.uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: urlWithExt.path) {
                return urlWithExt
            }
        }

        return nil
    }

    /// Check if media is cached
    func isCached(_ mediaID: UUID) -> Bool {
        return getCachedFileURL(mediaID) != nil
    }

    /// Delete from cache
    func deleteFromCache(_ mediaID: UUID) {
        if let url = getCachedFileURL(mediaID) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Clear all cache
    func clearCache() {
        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    /// Get cache size
    func getCacheSize() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var totalSize: Int64 = 0

        for case let fileURL as URL in enumerator {
            if let fileSize = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                totalSize += Int64(fileSize)
            }
        }

        return totalSize
    }

    /// Get formatted cache size
    var formattedCacheSize: String {
        let size = getCacheSize()
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }

    /// Clean old cache if exceeds limit
    func cleanCacheIfNeeded() {
        guard getCacheSize() > maxCacheSize else { return }

        guard let enumerator = FileManager.default.enumerator(
            at: cacheDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var files: [(url: URL, date: Date, size: Int64)] = []

        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
               let date = values.contentModificationDate,
               let size = values.fileSize {
                files.append((fileURL, date, Int64(size)))
            }
        }

        // Sort by date (oldest first)
        files.sort { $0.date < $1.date }

        var currentSize = getCacheSize()
        let targetSize = maxCacheSize / 2 // Clean to half capacity

        for file in files {
            if currentSize <= targetSize { break }
            try? FileManager.default.removeItem(at: file.url)
            currentSize -= file.size
        }
    }

    // MARK: - Media Attachment Creation

    /// Create MediaAttachment from UIImage
    func createAttachment(from image: UIImage) -> MediaAttachment? {
        guard let thumbnailData = generateThumbnail(from: image),
              let originalData = image.jpegData(compressionQuality: 0.8) else {
            return nil
        }

        return MediaAttachment(
            type: .image,
            thumbnailData: thumbnailData,
            originalSize: originalData.count,
            width: Int(image.size.width),
            height: Int(image.size.height),
            mimeType: "image/jpeg"
        )
    }

    /// Create MediaAttachment from video URL
    func createAttachment(from videoURL: URL) -> MediaAttachment? {
        guard let thumbnail = generateThumbnail(from: videoURL),
              let thumbnailData = generateThumbnail(from: thumbnail),
              let duration = getVideoDuration(from: videoURL),
              let dimensions = getVideoDimensions(from: videoURL),
              let fileSize = try? FileManager.default.attributesOfItem(atPath: videoURL.path)[.size] as? Int else {
            return nil
        }

        return MediaAttachment(
            type: .video,
            thumbnailData: thumbnailData,
            originalSize: fileSize,
            duration: duration,
            width: Int(abs(dimensions.width)),
            height: Int(abs(dimensions.height)),
            mimeType: "video/mp4"
        )
    }

    // MARK: - Transfer Progress

    func updateTransferProgress(_ mediaID: UUID, progress: Double) {
        if var transfer = currentTransfers[mediaID] {
            transfer.progress = progress
            currentTransfers[mediaID] = transfer
        }
    }

    func completeTransfer(_ mediaID: UUID) {
        if var transfer = currentTransfers[mediaID] {
            transfer.isComplete = true
            transfer.progress = 1.0
            currentTransfers[mediaID] = transfer
        }
    }

    func failTransfer(_ mediaID: UUID, error: String) {
        if var transfer = currentTransfers[mediaID] {
            transfer.error = error
            currentTransfers[mediaID] = transfer
        }
    }

    func removeTransfer(_ mediaID: UUID) {
        currentTransfers.removeValue(forKey: mediaID)
    }
}
