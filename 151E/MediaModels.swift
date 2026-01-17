import Foundation
import SwiftUI

// MARK: - Media Type

enum MediaType: String, Codable, CaseIterable {
    case image = "image"
    case video = "video"
    case thumbnail = "thumbnail"

    var icon: String {
        switch self {
        case .image: return "photo"
        case .video: return "video"
        case .thumbnail: return "photo.on.rectangle"
        }
    }

    var maxBLESize: Int {
        switch self {
        case .image: return 200_000      // 200KB
        case .video: return 0            // Wi-Fi only
        case .thumbnail: return 100_000  // 100KB
        }
    }
}

// MARK: - Media Attachment

struct MediaAttachment: Codable, Identifiable, Hashable {
    let id: UUID
    let type: MediaType
    let thumbnailData: Data?
    let originalSize: Int
    let duration: TimeInterval?
    let width: Int
    let height: Int
    let mimeType: String
    let createdAt: Date

    init(
        id: UUID = UUID(),
        type: MediaType,
        thumbnailData: Data? = nil,
        originalSize: Int,
        duration: TimeInterval? = nil,
        width: Int,
        height: Int,
        mimeType: String = "image/jpeg"
    ) {
        self.id = id
        self.type = type
        self.thumbnailData = thumbnailData
        self.originalSize = originalSize
        self.duration = duration
        self.width = width
        self.height = height
        self.mimeType = mimeType
        self.createdAt = Date()
    }

    // BLE転送可能かどうか
    var canTransferViaBLE: Bool {
        guard let data = thumbnailData else { return false }
        return data.count <= type.maxBLESize
    }

    // フォーマット済みサイズ
    var formattedSize: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(originalSize))
    }

    // フォーマット済み再生時間
    var formattedDuration: String? {
        guard let duration = duration else { return nil }
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: MediaAttachment, rhs: MediaAttachment) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Media Transfer Progress

struct MediaTransferProgress: Identifiable {
    let id: UUID
    let mediaID: UUID
    let peerID: String
    var progress: Double
    var isComplete: Bool
    var error: String?
    let startedAt: Date

    init(mediaID: UUID, peerID: String) {
        self.id = UUID()
        self.mediaID = mediaID
        self.peerID = peerID
        self.progress = 0.0
        self.isComplete = false
        self.error = nil
        self.startedAt = Date()
    }

    var isInProgress: Bool {
        !isComplete && error == nil
    }

    var formattedProgress: String {
        String(format: "%.0f%%", progress * 100)
    }
}

// MARK: - Media Request

struct MediaRequest: Codable, Identifiable {
    let id: UUID
    let mediaID: UUID
    let requesterPeerID: String
    let requestType: MediaRequestType
    let timestamp: Date

    init(mediaID: UUID, requesterPeerID: String, requestType: MediaRequestType) {
        self.id = UUID()
        self.mediaID = mediaID
        self.requesterPeerID = requesterPeerID
        self.requestType = requestType
        self.timestamp = Date()
    }
}

enum MediaRequestType: String, Codable {
    case thumbnail
    case original
    case stream
}

// MARK: - Media Message Data

struct MediaMessageData: Codable {
    let messageID: UUID
    let threadID: UUID
    let senderID: String
    let mediaType: MediaType
    let mediaID: UUID
    let thumbnailData: Data?
    let originalSize: Int
    let width: Int
    let height: Int
    let duration: TimeInterval?
    let timestamp: Date

    init(
        messageID: UUID = UUID(),
        threadID: UUID,
        senderID: String,
        mediaType: MediaType,
        mediaID: UUID,
        thumbnailData: Data?,
        originalSize: Int,
        width: Int,
        height: Int,
        duration: TimeInterval? = nil
    ) {
        self.messageID = messageID
        self.threadID = threadID
        self.senderID = senderID
        self.mediaType = mediaType
        self.mediaID = mediaID
        self.thumbnailData = thumbnailData
        self.originalSize = originalSize
        self.width = width
        self.height = height
        self.duration = duration
        self.timestamp = Date()
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let mediaTransferProgress = Notification.Name("mediaTransferProgress")
    static let mediaTransferComplete = Notification.Name("mediaTransferComplete")
}
