import Foundation
import SwiftUI

// MARK: - Message Priority
enum MessagePriority: String, Codable, CaseIterable {
    case emergency = "緊急"  // 24時間
    case high = "重要"       // 6時間
    case normal = "通常"     // 30分（デフォルト）
    case low = "低"          // 15分

    var color: String {
        switch self {
        case .emergency: return "red"
        case .high: return "orange"
        case .normal: return "blue"
        case .low: return "gray"
        }
    }

    var icon: String {
        switch self {
        case .emergency: return "exclamationmark.triangle.fill"
        case .high: return "exclamationmark.circle.fill"
        case .normal: return "message.fill"
        case .low: return "message"
        }
    }

    // TTL（秒単位）
    var ttlSeconds: TimeInterval {
        switch self {
        case .emergency: return 24 * 60 * 60  // 24時間
        case .high: return 6 * 60 * 60        // 6時間
        case .normal: return 30 * 60          // 30分
        case .low: return 15 * 60             // 15分
        }
    }
}

// MARK: - Thread Category
enum ThreadCategory: String, Codable, CaseIterable {
    case normal = "通常"
    case crying = "😭 泣けた"
    case hotNow = "🔥 今ハマってる"
    case askMe = "💡 教えて"
    case recommend = "✨ おすすめ"
    case vent = "💨 愚痴りたい"
    case celebrate = "🎉 祝いたい"
    case scary = "😱 怖かった"
    case surprise = "😲 驚いた"
    case grateful = "🙏 感謝"
    case emergency = "🆘 緊急"
    
    var emoji: String {
        switch self {
        case .crying: return "😭"
        case .hotNow: return "🔥"
        case .askMe: return "💡"
        case .recommend: return "✨"
        case .vent: return "💨"
        case .celebrate: return "🎉"
        case .scary: return "😱"
        case .surprise: return "😲"
        case .grateful: return "🙏"
        case .emergency: return "🆘"
        case .normal: return "💬"
        }
    }
    
    // エラー解消: shortNameを追加
    var shortName: String {
        switch self {
        case .crying: return "泣けた"
        case .hotNow: return "今話題"
        case .askMe: return "教えて"
        case .recommend: return "おすすめ"
        case .vent: return "愚痴"
        case .celebrate: return "お祝い"
        case .scary: return "怖い話"
        case .surprise: return "驚き"
        case .grateful: return "感謝"
        case .emergency: return "緊急"
        case .normal: return "通常"
        }
    }

    // カテゴリ別デフォルトTTL（秒単位）
    var defaultTTLSeconds: TimeInterval {
        switch self {
        case .emergency: return 24 * 60 * 60  // 緊急: 24時間
        default: return 15 * 60               // その他すべて: 15分
        }
    }
}

// MARK: - Models

struct Message: Identifiable, Codable, Hashable {
    let id: UUID
    let content: String
    let timestamp: Date
    let senderID: String
    let threadID: UUID
    let signature: String?
    let publicKey: String?
    let isVerified: Bool
    let priority: MessagePriority
    let expiresAt: Date?

    // MARK: - Media Fields
    let mediaType: MediaType?
    let mediaID: UUID?
    let thumbnailData: Data?
    let originalMediaSize: Int?
    let mediaDuration: TimeInterval?
    let mediaWidth: Int?
    let mediaHeight: Int?

    // MARK: - Computed Properties

    var hasMedia: Bool {
        mediaType != nil && mediaID != nil
    }

    var isImageMessage: Bool {
        mediaType == .image
    }

    var isVideoMessage: Bool {
        mediaType == .video
    }

    var formattedMediaSize: String? {
        guard let size = originalMediaSize else { return nil }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(size))
    }

    var formattedDuration: String? {
        guard let duration = mediaDuration else { return nil }
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    // MARK: - Initializers

    init(
        id: UUID,
        content: String,
        timestamp: Date,
        senderID: String,
        threadID: UUID,
        signature: String?,
        publicKey: String?,
        isVerified: Bool,
        priority: MessagePriority,
        expiresAt: Date?,
        mediaType: MediaType? = nil,
        mediaID: UUID? = nil,
        thumbnailData: Data? = nil,
        originalMediaSize: Int? = nil,
        mediaDuration: TimeInterval? = nil,
        mediaWidth: Int? = nil,
        mediaHeight: Int? = nil
    ) {
        self.id = id
        self.content = content
        self.timestamp = timestamp
        self.senderID = senderID
        self.threadID = threadID
        self.signature = signature
        self.publicKey = publicKey
        self.isVerified = isVerified
        self.priority = priority
        self.expiresAt = expiresAt
        self.mediaType = mediaType
        self.mediaID = mediaID
        self.thumbnailData = thumbnailData
        self.originalMediaSize = originalMediaSize
        self.mediaDuration = mediaDuration
        self.mediaWidth = mediaWidth
        self.mediaHeight = mediaHeight
    }

    // Hashable準拠
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: Message, rhs: Message) -> Bool {
        return lhs.id == rhs.id
    }
}

struct Thread: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var category: ThreadCategory
    var messages: [Message]
    let createdAt: Date
    var lastUpdate: Date
    var participants: [String] // 参加者のIDリスト
    var extendedSeconds: TimeInterval = 0 // 延長された秒数
    var emptyParticipantsSince: Date? = nil // 参加者が0になった時刻（1分経過で自動削除）

    // 計算プロパティ: メッセージ数
    var messageCount: Int {
        return messages.count
    }

    // 計算プロパティ: 最新メッセージ
    var latestMessage: Message? {
        return messages.sorted(by: { $0.timestamp < $1.timestamp }).last
    }

    // 有効期限の計算
    var expiresAt: Date {
        return createdAt.addingTimeInterval(category.defaultTTLSeconds + extendedSeconds)
    }

    // 残り時間（秒）
    var remainingSeconds: TimeInterval {
        return max(0, expiresAt.timeIntervalSince(Date()))
    }

    // 期限切れかどうか
    var isExpired: Bool {
        return remainingSeconds <= 0
    }

    // 参加者数
    var participantCount: Int {
        return participants.count
    }

    // 参加者を追加（重複チェック付き）
    mutating func addParticipant(_ participantID: String) {
        if !participants.contains(participantID) {
            participants.append(participantID)
            // 参加者が追加されたらemptyタイマーをリセット
            emptyParticipantsSince = nil
        }
    }

    // 参加者を削除
    mutating func removeParticipant(_ participantID: String) {
        participants.removeAll { $0 == participantID }
        // 参加者が0になったら時刻を記録
        if participants.isEmpty && emptyParticipantsSince == nil {
            emptyParticipantsSince = Date()
        }
    }

    // 1分以上参加者がいない状態かどうか
    var shouldBeDeleted: Bool {
        guard let emptySince = emptyParticipantsSince else { return false }
        return Date().timeIntervalSince(emptySince) >= 60 // 60秒 = 1分
    }

    // 延長時間を追加
    mutating func extendTime(by seconds: TimeInterval) {
        extendedSeconds += seconds
    }

    // Hashable準拠
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: Thread, rhs: Thread) -> Bool {
        return lhs.id == rhs.id
    }
}

struct MessageEscalation: Identifiable, Codable {
    let id: UUID
    let threadID: UUID
    let requesterID: String
    var approvedBy: [String] // 承認したユーザーIDのリスト
    let createdAt: Date
}

// MARK: - Reports

enum ReportReason: String, Codable, CaseIterable, Identifiable {
    case spam = "スパム"
    case harassment = "ハラスメント"
    case inappropriate = "不適切な内容"
    case fake = "虚偽情報"
    case other = "その他"
    
    var id: String { self.rawValue }
    
    var icon: String {
        switch self {
        case .spam: return "exclamationmark.bubble.fill"
        case .harassment: return "exclamationmark.triangle.fill"
        case .inappropriate: return "eye.slash.fill"
        case .fake: return "checkmark.shield.fill"
        case .other: return "questionmark.circle.fill"
        }
    }
}

struct UserReport: Identifiable, Codable {
    let id: UUID
    let targetID: String
    let reason: ReportReason
    let details: String?
    let reporterID: String
    let timestamp: Date
    
    // イニシャライザの柔軟性を持たせる
    init(targetID: String, reason: ReportReason, details: String?, reporterID: String) {
        self.id = UUID()
        self.targetID = targetID
        self.reason = reason
        self.details = details
        self.reporterID = reporterID
        self.timestamp = Date()
    }
}
