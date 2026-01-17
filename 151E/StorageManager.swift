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
    var createdAt: Date
    var participants: [String]

    @Relationship(deleteRule: .cascade, inverse: \StoredMessage.thread)
    var messages: [StoredMessage] = []

    init(id: UUID, title: String, category: ThreadCategory, lastUpdate: Date = Date(), createdAt: Date = Date(), participants: [String] = []) {
        self.id = id
        self.title = title
        self.categoryRawValue = category.rawValue
        self.lastUpdate = lastUpdate
        self.createdAt = createdAt
        self.participants = participants
    }
    
    var category: ThreadCategory {
        ThreadCategory(rawValue: categoryRawValue) ?? .hotNow
    }
    
    // StoredThread -> App Model Thread
    func toThread() -> Thread {
        let mappedMessages = messages.map { $0.toMessage() }.sorted { $0.timestamp < $1.timestamp }
        // 保存された参加者リストを使用、空の場合はメッセージから復元
        let participantList = participants.isEmpty
            ? Array(Set(mappedMessages.map { $0.senderID }))
            : participants

        return Thread(
            id: id,
            title: title,
            category: category,
            messages: mappedMessages,
            createdAt: createdAt,
            lastUpdate: lastUpdate,
            participants: participantList
        )
    }

    // App Model Thread -> StoredThread
    static func from(_ thread: Thread) -> StoredThread {
        return StoredThread(
            id: thread.id,
            title: thread.title,
            category: thread.category,
            lastUpdate: thread.lastUpdate,
            createdAt: thread.createdAt,
            participants: thread.participants
        )
    }

    // 既存のStoredThreadを更新
    func update(from thread: Thread) {
        self.title = thread.title
        self.categoryRawValue = thread.category.rawValue
        self.lastUpdate = thread.lastUpdate
        self.participants = thread.participants
    }
}

@Model
class StoredMessage {
    @Attribute(.unique) var id: UUID
    var content: String
    var timestamp: Date
    var senderID: String
    var threadID: UUID
    var signature: String?
    var publicKey: String?
    var priorityRawValue: String
    var expiresAt: Date?

    // MARK: - Media Fields
    var mediaTypeRawValue: String?
    var mediaID: UUID?
    var thumbnailData: Data?
    var localMediaPath: String?
    var originalMediaSize: Int?
    var mediaDuration: Double?
    var mediaWidth: Int?
    var mediaHeight: Int?

    var thread: StoredThread?

    init(
        id: UUID,
        content: String,
        timestamp: Date,
        senderID: String,
        threadID: UUID,
        signature: String?,
        publicKey: String?,
        priority: MessagePriority = .normal,
        expiresAt: Date? = nil,
        mediaType: MediaType? = nil,
        mediaID: UUID? = nil,
        thumbnailData: Data? = nil,
        localMediaPath: String? = nil,
        originalMediaSize: Int? = nil,
        mediaDuration: Double? = nil,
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
        self.priorityRawValue = priority.rawValue
        self.expiresAt = expiresAt
        self.mediaTypeRawValue = mediaType?.rawValue
        self.mediaID = mediaID
        self.thumbnailData = thumbnailData
        self.localMediaPath = localMediaPath
        self.originalMediaSize = originalMediaSize
        self.mediaDuration = mediaDuration
        self.mediaWidth = mediaWidth
        self.mediaHeight = mediaHeight
    }

    var priority: MessagePriority {
        MessagePriority(rawValue: priorityRawValue) ?? .normal
    }

    var mediaType: MediaType? {
        guard let rawValue = mediaTypeRawValue else { return nil }
        return MediaType(rawValue: rawValue)
    }

    func toMessage() -> Message {
        return Message(
            id: id,
            content: content,
            timestamp: timestamp,
            senderID: senderID,
            threadID: threadID,
            signature: signature,
            publicKey: publicKey,
            isVerified: true,
            priority: priority,
            expiresAt: expiresAt,
            mediaType: mediaType,
            mediaID: mediaID,
            thumbnailData: thumbnailData,
            originalMediaSize: originalMediaSize,
            mediaDuration: mediaDuration,
            mediaWidth: mediaWidth,
            mediaHeight: mediaHeight
        )
    }
}

class StorageManager: ObservableObject {
    static let shared = StorageManager()
    private var modelContext: ModelContext?
    private var modelContainer: ModelContainer?
    private var isInitialized = false
    private var hasAttemptedRecovery = false

    init() {
        setupContainer()
    }

    private func setupContainer() {
        do {
            let schema = Schema([StoredThread.self, StoredMessage.self])
            let configuration = ModelConfiguration("ThreadStore", schema: schema, isStoredInMemoryOnly: false)
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
            if let container = modelContainer {
                modelContext = ModelContext(container)
                isInitialized = true
                print("✅ StorageManager: ModelContext初期化成功")
            }
        } catch {
            print("❌ StorageManager: ModelContainer作成失敗: \(error)")
            // スキーマ不整合の可能性があるため、データベースを削除して再作成
            if !hasAttemptedRecovery {
                hasAttemptedRecovery = true
                deleteCorruptedDatabase()
                setupContainer()
            }
        }
    }

    private func deleteCorruptedDatabase() {
        let fileManager = FileManager.default
        guard let appSupportURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            print("⚠️ Application Support ディレクトリが見つかりません")
            return
        }

        // SwiftData/CoreDataのデフォルトストアファイルを削除
        let storeFiles = ["default.store", "default.store-shm", "default.store-wal"]
        for fileName in storeFiles {
            let fileURL = appSupportURL.appendingPathComponent(fileName)
            if fileManager.fileExists(atPath: fileURL.path) {
                do {
                    try fileManager.removeItem(at: fileURL)
                    print("🗑️ 破損したデータベースファイルを削除: \(fileName)")
                } catch {
                    print("❌ ファイル削除失敗: \(fileName) - \(error)")
                }
            }
        }
    }

    @MainActor
    func setContext(_ context: ModelContext) {
        // 外部から設定された場合は上書き
        self.modelContext = context
    }
    
    // MARK: - Save Operations

    @MainActor
    func saveThread(_ thread: Thread) {
        guard let context = modelContext else {
            print("⚠️ [Storage] saveThread失敗: modelContextがnil")
            return
        }

        // Upsertロジック: 既存のスレッドを検索
        let threadID = thread.id
        let descriptor = FetchDescriptor<StoredThread>(predicate: #Predicate { $0.id == threadID })

        do {
            let existingThreads = try context.fetch(descriptor)

            let storedThread: StoredThread
            if let existing = existingThreads.first {
                // 既存スレッドを更新
                existing.update(from: thread)
                storedThread = existing
                print("🔄 [Storage] スレッド更新: \(thread.title)")
            } else {
                // 新規スレッドを作成
                storedThread = StoredThread.from(thread)
                context.insert(storedThread)
                print("➕ [Storage] 新規スレッド保存: \(thread.title)")
            }

            // メッセージの保存（重複チェック付き）
            let existingMessageIDs = Set(storedThread.messages.map { $0.id })
            var newMessageCount = 0

            for msg in thread.messages {
                // 既存メッセージはスキップ
                if existingMessageIDs.contains(msg.id) { continue }

                let storedMsg = StoredMessage(
                    id: msg.id,
                    content: msg.content,
                    timestamp: msg.timestamp,
                    senderID: msg.senderID,
                    threadID: msg.threadID,
                    signature: msg.signature,
                    publicKey: msg.publicKey,
                    priority: msg.priority,
                    expiresAt: msg.expiresAt,
                    mediaType: msg.mediaType,
                    mediaID: msg.mediaID,
                    thumbnailData: msg.thumbnailData,
                    originalMediaSize: msg.originalMediaSize,
                    mediaDuration: msg.mediaDuration,
                    mediaWidth: msg.mediaWidth,
                    mediaHeight: msg.mediaHeight
                )
                storedMsg.thread = storedThread
                context.insert(storedMsg)
                newMessageCount += 1
            }

            try context.save()
            print("✅ [Storage] 保存完了: \(thread.title) (新規メッセージ: \(newMessageCount)件)")
        } catch {
            print("❌ [Storage] 保存失敗: \(error)")
            // テーブルが存在しないエラーの場合、データベースを再作成
            if error.localizedDescription.contains("no such table") || error.localizedDescription.contains("ZSTOREDTHREAD") {
                print("🔧 [Storage] スキーマ破損を検出、データベースを再作成します")
                recoverFromCorruption()
            }
        }
    }

    private func recoverFromCorruption() {
        guard !hasAttemptedRecovery else { return }
        hasAttemptedRecovery = true
        deleteCorruptedDatabase()
        // コンテナを再作成
        do {
            let schema = Schema([StoredThread.self, StoredMessage.self])
            let configuration = ModelConfiguration("ThreadStore", schema: schema, isStoredInMemoryOnly: false)
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
            if let container = modelContainer {
                modelContext = ModelContext(container)
                isInitialized = true
                print("✅ [Storage] データベース再作成成功")
            }
        } catch {
            print("❌ [Storage] データベース再作成失敗: \(error)")
        }
    }

    @MainActor
    func deleteThread(_ threadID: UUID) {
        guard let context = modelContext else { return }

        let descriptor = FetchDescriptor<StoredThread>(predicate: #Predicate { $0.id == threadID })

        do {
            let threads = try context.fetch(descriptor)
            for thread in threads {
                context.delete(thread)
            }
            try context.save()
        } catch {
            print("Failed to delete thread: \(error)")
        }
    }
    
    @MainActor
    func fetchThreads() -> [Thread] {
        guard let context = modelContext else {
            print("⚠️ [Storage] fetchThreads失敗: modelContextがnil")
            return []
        }
        do {
            let descriptor = FetchDescriptor<StoredThread>(sortBy: [SortDescriptor(\.lastUpdate, order: .reverse)])
            let storedThreads = try context.fetch(descriptor)
            let threads = storedThreads.map { $0.toThread() }
            print("📂 [Storage] スレッド読み込み: \(threads.count)件")
            return threads
        } catch {
            print("❌ [Storage] スレッド読み込み失敗: \(error)")
            return []
        }
    }
    
    // エイリアスを追加
    @MainActor
    func fetchAllThreads() -> [Thread] {
        return fetchThreads()
    }

    // MARK: - Media File Operations

    private var mediaDirectory: URL {
        let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        let mediaDir = paths[0].appendingPathComponent("MediaFiles")

        if !FileManager.default.fileExists(atPath: mediaDir.path) {
            try? FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        }

        return mediaDir
    }

    /// Save media file to documents directory
    func saveMediaFile(_ data: Data, mediaID: UUID, fileExtension: String = "dat") -> URL? {
        let fileName = "\(mediaID.uuidString).\(fileExtension)"
        let fileURL = mediaDirectory.appendingPathComponent(fileName)

        do {
            try data.write(to: fileURL)
            print("Saved media file: \(fileName)")
            return fileURL
        } catch {
            print("Failed to save media file: \(error)")
            return nil
        }
    }

    /// Load media file from documents directory
    func loadMediaFile(_ mediaID: UUID) -> Data? {
        // Try common extensions
        let extensions = ["dat", "jpg", "jpeg", "png", "mp4", "mov"]

        for ext in extensions {
            let fileName = "\(mediaID.uuidString).\(ext)"
            let fileURL = mediaDirectory.appendingPathComponent(fileName)

            if FileManager.default.fileExists(atPath: fileURL.path),
               let data = try? Data(contentsOf: fileURL) {
                return data
            }
        }

        return nil
    }

    /// Get media file URL
    func getMediaFileURL(_ mediaID: UUID) -> URL? {
        let extensions = ["dat", "jpg", "jpeg", "png", "mp4", "mov"]

        for ext in extensions {
            let fileName = "\(mediaID.uuidString).\(ext)"
            let fileURL = mediaDirectory.appendingPathComponent(fileName)

            if FileManager.default.fileExists(atPath: fileURL.path) {
                return fileURL
            }
        }

        return nil
    }

    /// Delete media file
    func deleteMediaFile(_ mediaID: UUID) {
        if let url = getMediaFileURL(mediaID) {
            try? FileManager.default.removeItem(at: url)
            print("Deleted media file: \(mediaID)")
        }
    }

    /// Check if media file exists
    func mediaFileExists(_ mediaID: UUID) -> Bool {
        return getMediaFileURL(mediaID) != nil
    }

    /// Get total media storage size
    func getMediaStorageSize() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: mediaDirectory,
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

    /// Get formatted media storage size
    var formattedMediaStorageSize: String {
        let size = getMediaStorageSize()
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }

    /// Clear all media files
    func clearMediaStorage() {
        try? FileManager.default.removeItem(at: mediaDirectory)
        try? FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        print("Cleared all media files")
    }
}
