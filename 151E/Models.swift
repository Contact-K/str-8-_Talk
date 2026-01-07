import Foundation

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
}

// MARK: - Thread Category (感情・体験ベース)

enum ThreadCategory: String, Codable, CaseIterable {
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
        }
    }
    
    var shortName: String {
        switch self {
        case .crying: return "泣けた"
        case .hotNow: return "ハマり中"
        case .askMe: return "教えて"
        case .recommend: return "おすすめ"
        case .vent: return "愚痴"
        case .celebrate: return "祝い"
        case .scary: return "怖い"
        case .surprise: return "驚き"
        case .grateful: return "感謝"
        case .emergency: return "緊急"
        }
    }
    
    var fishColor: String {
        switch self {
        case .crying: return "blue"
        case .hotNow: return "red"
        case .askMe: return "yellow"
        case .recommend: return "pink"
        case .vent: return "gray"
        case .celebrate: return "gold"
        case .scary: return "purple"
        case .surprise: return "cyan"
        case .grateful: return "green"
        case .emergency: return "red"
        }
    }
}

// MARK: - Thread Model

struct Thread: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var category: ThreadCategory
    var messages: [Message]
    var participants: [String] = [] // 参加者
    var createdAt: Date = Date() // 作成日時
    var lastUpdate: Date = Date()
    var isExpired: Bool {
        guard !messages.isEmpty else { return false }
        return messages.allSatisfy { $0.isExpired }
    }
    
    var messageCount: Int {
        messages.count
    }
    
    var latestMessage: Message? {
        messages.sorted(by: { $0.timestamp > $1.timestamp }).first
    }
    
    var emergencyMessageCount: Int {
        messages.filter { $0.priority == .emergency }.count
    }
    
    static func == (lhs: Thread, rhs: Thread) -> Bool {
        lhs.id == rhs.id && lhs.messages.count == rhs.messages.count && lhs.lastUpdate == rhs.lastUpdate
    }
}

extension Thread {
    static let defaultThreads: [Thread] = [
        Thread(id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!, title: "😭 泣けた", category: .crying, messages: []),
        Thread(id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!, title: "🔥 今ハマってる", category: .hotNow, messages: []),
        Thread(id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!, title: "💡 教えて", category: .askMe, messages: []),
        Thread(id: UUID(uuidString: "44444444-4444-4444-4444-444444444444")!, title: "✨ おすすめ", category: .recommend, messages: []),
        Thread(id: UUID(uuidString: "55555555-5555-5555-5555-555555555555")!, title: "💨 愚痴りたい", category: .vent, messages: []),
        Thread(id: UUID(uuidString: "66666666-6666-6666-6666-666666666666")!, title: "🎉 祝いたい", category: .celebrate, messages: []),
        Thread(id: UUID(uuidString: "77777777-7777-7777-7777-777777777777")!, title: "😱 怖かった", category: .scary, messages: []),
        Thread(id: UUID(uuidString: "88888888-8888-8888-8888-888888888888")!, title: "😲 驚いた", category: .surprise, messages: []),
        Thread(id: UUID(uuidString: "99999999-9999-9999-9999-999999999999")!, title: "🙏 感謝", category: .grateful, messages: []),
        Thread(id: UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!, title: "🆘 緊急", category: .emergency, messages: [])
    ]
}

// MARK: - Message Model

struct Message: Identifiable, Codable {
    let id: UUID
    let content: String
    let timestamp: Date
    let senderID: String
    let threadID: UUID
    let signature: Data?
    let publicKey: Data?
    var isVerified: Bool = false
    var priority: MessagePriority = .normal
    var expiresAt: Date? // TTL期限
    
    var timeRemaining: String {
        guard let expiresAt = expiresAt else { return "無期限" }
        let remaining = expiresAt.timeIntervalSinceNow
        if remaining <= 0 { return "期限切れ" }
        
        let minutes = Int(remaining / 60)
        if minutes < 60 {
            return "\(minutes)分"
        } else {
            let hours = minutes / 60
            return "\(hours)時間"
        }
    }
    
    var isExpired: Bool {
        guard let expiresAt = expiresAt else { return false }
        return Date() > expiresAt
    }
}

// MARK: - Message Escalation

struct MessageEscalation: Codable {
    let messageID: UUID
    let threadID: UUID
    let priority: MessagePriority
    let timestamp: Date
}

// MARK: - User Report

struct UserReport: Codable, Identifiable {
    let id: UUID
    let reportedDeviceName: String
    let reportedPublicKey: Data?
    let reporterDeviceName: String
    let reportReason: ReportReason
    let description: String?
    let threadID: UUID?
    let messageID: UUID?
    let timestamp: Date
    let signature: Data?
    
    init(
        reportedDeviceName: String,
        reportedPublicKey: Data?,
        reporterDeviceName: String,
        reportReason: ReportReason,
        description: String? = nil,
        threadID: UUID? = nil,
        messageID: UUID? = nil,
        signature: Data? = nil
    ) {
        self.id = UUID()
        self.reportedDeviceName = reportedDeviceName
        self.reportedPublicKey = reportedPublicKey
        self.reporterDeviceName = reporterDeviceName
        self.reportReason = reportReason
        self.description = description
        self.threadID = threadID
        self.messageID = messageID
        self.timestamp = Date()
        self.signature = signature
    }
}

enum ReportReason: String, Codable, CaseIterable {
    case spam = "スパム"
    case harassment = "ハラスメント"
    case inappropriate = "不適切な内容"
    case fake = "虚偽情報"
    case other = "その他"
    
    var icon: String {
        switch self {
        case .spam: return "exclamationmark.bubble.fill"
        case .harassment: return "exclamationmark.triangle.fill"
        case .inappropriate: return "eye.slash.fill"
        case .fake: return "checkmark.shield.fill"
        case .other: return "ellipsis.circle.fill"
        }
    }
}
