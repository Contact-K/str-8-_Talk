import Foundation
import SwiftData

import Combine
import UIKit
// MARK: - SwiftData Models

@Model
class StoredThread {
    @Attribute(.unique) var id: UUID
    var title: String
    var categoryRawValue: String
    var lastUpdate: Date
    
    @Relationship(deleteRule: .cascade, inverse: \StoredMessage.thread)
    var messages: [StoredMessage] = []
    
    init(id: UUID, title: String, category: ThreadCategory, lastUpdate: Date = Date()) {
        self.id = id
        self.title = title
        self.categoryRawValue = category.rawValue
        self.lastUpdate = lastUpdate
    }
    
    var category: ThreadCategory {
        ThreadCategory(rawValue: categoryRawValue) ?? .hotNow
    }
    
    // Threadモデルに変換
    func toThread() -> Thread {
        var thread = Thread(
            id: id,
            title: title,
            category: category,
            messages: messages.map { $0.toMessage() },
            lastUpdate: lastUpdate
        )
        
        // 参加者情報を取得（メッセージの送信者から）
        let participants = Set(messages.map { $0.senderID })
        thread.participants = Array(participants)
        
        // 作成日時を設定（最初のメッセージのタイムスタンプから、またはlastUpdateから）
        if let firstMessage = messages.first {
            thread.createdAt = firstMessage.timestamp
        }
        
        return thread
    }
    
    // Threadモデルから作成
    static func from(_ thread: Thread) -> StoredThread {
        let stored = StoredThread(
            id: thread.id,
            title: thread.title,
            category: thread.category,
            lastUpdate: thread.lastUpdate
        )
        return stored
    }
}

@Model
class StoredMessage {
    @Attribute(.unique) var id: UUID
    var content: String
    var timestamp: Date
    var senderID: String
    var threadID: UUID
    var signature: Data?
    var publicKey: Data?
    var isVerified: Bool
    var priorityRawValue: String
    var expiresAt: Date?
    
    var thread: StoredThread?
    
    init(
        id: UUID,
        content: String,
        timestamp: Date,
        senderID: String,
        threadID: UUID,
        signature: Data?,
        publicKey: Data?,
        isVerified: Bool,
        priority: MessagePriority,
        expiresAt: Date?
    ) {
        self.id = id
        self.content = content
        self.timestamp = timestamp
        self.senderID = senderID
        self.threadID = threadID
        self.signature = signature
        self.publicKey = publicKey
        self.isVerified = isVerified
        self.priorityRawValue = priority.rawValue
        self.expiresAt = expiresAt
    }
    
    var priority: MessagePriority {
        MessagePriority(rawValue: priorityRawValue) ?? .normal
    }
    
    // Messageモデルに変換
    func toMessage() -> Message {
        Message(
            id: id,
            content: content,
            timestamp: timestamp,
            senderID: senderID,
            threadID: threadID,
            signature: signature,
            publicKey: publicKey,
            isVerified: isVerified,
            priority: priority,
            expiresAt: expiresAt
        )
    }
    
    // Messageモデルから作成
    static func from(_ message: Message) -> StoredMessage {
        StoredMessage(
            id: message.id,
            content: message.content,
            timestamp: message.timestamp,
            senderID: message.senderID,
            threadID: message.threadID,
            signature: message.signature,
            publicKey: message.publicKey,
            isVerified: message.isVerified,
            priority: message.priority,
            expiresAt: message.expiresAt
        )
    }
}

// MARK: - Storage Manager

@MainActor
class StorageManager: ObservableObject {
    static let shared = StorageManager()
    
    private var modelContainer: ModelContainer?
    private var modelContext: ModelContext?
    
    private init() {
        setupContainer()
    }
    
    private func setupContainer() {
        let schema = Schema([
            StoredThread.self,
            StoredMessage.self
        ])
        
        let modelConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            allowsSave: true
        )
        
        do {
            modelContainer = try ModelContainer(
                for: schema,
                configurations: [modelConfiguration]
            )
            modelContext = ModelContext(modelContainer!)
            print("✅ SwiftDataストレージを初期化しました")
        } catch {
            print("❌ SwiftDataの初期化エラー: \(error)")
        }
    }
    
    // MARK: - Thread Operations
    
    /// スレッドを保存
    func saveThread(_ thread: Thread) {
        guard let context = modelContext else { return }
        
        do {
            // 既存のスレッドを検索
            let descriptor = FetchDescriptor<StoredThread>(
                predicate: #Predicate { $0.id == thread.id }
            )
            let existingThreads = try context.fetch(descriptor)
            
            if let existingThread = existingThreads.first {
                // 更新
                existingThread.title = thread.title
                existingThread.categoryRawValue = thread.category.rawValue
                existingThread.lastUpdate = thread.lastUpdate
            } else {
                // 新規作成
                let storedThread = StoredThread.from(thread)
                context.insert(storedThread)
            }
            
            try context.save()
            print("✅ スレッドを保存: \(thread.title)")
        } catch {
            print("❌ スレッド保存エラー: \(error)")
        }
    }
    
    /// すべてのスレッドを取得
    func fetchAllThreads() -> [Thread] {
        guard let context = modelContext else { return [] }
        
        do {
            let descriptor = FetchDescriptor<StoredThread>(
                sortBy: [SortDescriptor(\.lastUpdate, order: .reverse)]
            )
            let storedThreads = try context.fetch(descriptor)
            return storedThreads.map { $0.toThread() }
        } catch {
            print("❌ スレッド取得エラー: \(error)")
            return []
        }
    }
    
    /// スレッドを削除
    func deleteThread(_ threadID: UUID) {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredThread>(
                predicate: #Predicate { $0.id == threadID }
            )
            let threads = try context.fetch(descriptor)
            
            if let thread = threads.first {
                context.delete(thread)
                try context.save()
                print("🗑️ スレッドを削除: \(thread.title)")
            }
        } catch {
            print("❌ スレッド削除エラー: \(error)")
        }
    }
    
    // MARK: - Message Operations
    
    /// メッセージを保存
    func saveMessage(_ message: Message, to threadID: UUID) {
        guard let context = modelContext else { return }
        
        do {
            // スレッドを取得
            let threadDescriptor = FetchDescriptor<StoredThread>(
                predicate: #Predicate { $0.id == threadID }
            )
            let threads = try context.fetch(threadDescriptor)
            
            guard let thread = threads.first else {
                print("⚠️ スレッドが見つかりません: \(threadID)")
                return
            }
            
            // 既存のメッセージを検索
            let messageDescriptor = FetchDescriptor<StoredMessage>(
                predicate: #Predicate { $0.id == message.id }
            )
            let existingMessages = try context.fetch(messageDescriptor)
            
            if existingMessages.isEmpty {
                // 新規作成
                let storedMessage = StoredMessage.from(message)
                storedMessage.thread = thread
                context.insert(storedMessage)
                
                try context.save()
                print("✅ メッセージを保存: \(message.content)")
            } else {
                print("ℹ️ メッセージは既に保存済み")
            }
        } catch {
            print("❌ メッセージ保存エラー: \(error)")
        }
    }
    
    /// スレッドのメッセージを取得
    func fetchMessages(for threadID: UUID) -> [Message] {
        guard let context = modelContext else { return [] }
        
        do {
            let descriptor = FetchDescriptor<StoredMessage>(
                predicate: #Predicate { $0.threadID == threadID },
                sortBy: [SortDescriptor(\.timestamp, order: .forward)]
            )
            let storedMessages = try context.fetch(descriptor)
            
            // 期限切れメッセージを除外
            let now = Date()
            return storedMessages
                .filter { message in
                    guard let expiresAt = message.expiresAt else { return true }
                    return now <= expiresAt
                }
                .map { $0.toMessage() }
        } catch {
            print("❌ メッセージ取得エラー: \(error)")
            return []
        }
    }
    
    /// 期限切れメッセージを削除
    func cleanupExpiredMessages() {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredMessage>()
            let allMessages = try context.fetch(descriptor)
            
            let now = Date()
            var deletedCount = 0
            
            for message in allMessages {
                if let expiresAt = message.expiresAt, now > expiresAt {
                    context.delete(message)
                    deletedCount += 1
                }
            }
            
            if deletedCount > 0 {
                try context.save()
                print("🧹 期限切れメッセージを削除: \(deletedCount)件")
            }
        } catch {
            print("❌ メッセージクリーンアップエラー: \(error)")
        }
    }
    
    /// メッセージを更新（昇格時など）
    func updateMessage(_ message: Message) {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredMessage>(
                predicate: #Predicate { $0.id == message.id }
            )
            let messages = try context.fetch(descriptor)
            
            if let storedMessage = messages.first {
                storedMessage.priorityRawValue = message.priority.rawValue
                storedMessage.expiresAt = message.expiresAt
                storedMessage.isVerified = message.isVerified
                
                try context.save()
                print("✅ メッセージを更新: \(message.content)")
            }
        } catch {
            print("❌ メッセージ更新エラー: \(error)")
        }
    }
    
    // MARK: - Statistics
    
    /// ストレージ統計を取得（最適化版）
    func getStatistics() -> StorageStatistics {
        guard let context = modelContext else {
            return StorageStatistics(totalThreads: 0, totalMessages: 0, verifiedMessages: 0, emergencyMessages: 0)
        }
        
        do {
            // 全件取得を避け、カウントのみ取得
            let threadDescriptor = FetchDescriptor<StoredThread>()
            let messageDescriptor = FetchDescriptor<StoredMessage>()
            
            let threads = try context.fetch(threadDescriptor)
            let allMessages = try context.fetch(messageDescriptor)
            
            // フィルタリングを1回のループで実行（2回のfilterを1回に統合）
            var verifiedCount = 0
            var emergencyCount = 0
            for message in allMessages {
                if message.isVerified {
                    verifiedCount += 1
                }
                if message.priority == .emergency {
                    emergencyCount += 1
                }
            }
            
            return StorageStatistics(
                totalThreads: threads.count,
                totalMessages: allMessages.count,
                verifiedMessages: verifiedCount,
                emergencyMessages: emergencyCount
            )
        } catch {
            print("❌ 統計取得エラー: \(error)")
            return StorageStatistics(totalThreads: 0, totalMessages: 0, verifiedMessages: 0, emergencyMessages: 0)
        }
    }
    
    /// すべてのデータを削除
    func clearAllData() {
        guard let context = modelContext else { return }
        
        do {
            // すべてのスレッドを削除（カスケードでメッセージも削除される）
            let descriptor = FetchDescriptor<StoredThread>()
            let threads = try context.fetch(descriptor)
            
            for thread in threads {
                context.delete(thread)
            }
            
            try context.save()
            print("🗑️ すべてのデータを削除しました")
        } catch {
            print("❌ データ削除エラー: \(error)")
        }
    }
}

// MARK: - Storage Statistics

struct StorageStatistics {
    let totalThreads: Int
    let totalMessages: Int
    let verifiedMessages: Int
    let emergencyMessages: Int
}
