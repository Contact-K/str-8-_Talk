import MultipeerConnectivity
import Combine
import CryptoKit
import UIKit

// スレッド参加通知用
struct ThreadJoinNotification: Codable {
    let threadID: UUID
    let participantName: String
    let timestamp: Date
}

// 待機状態通知用
struct TypingStatusNotification: Codable {
    let threadID: UUID
    let participantName: String
    let isTyping: Bool
    let timestamp: Date
}

// ウォッチパーティー状態通知用
struct WatchPartyStateNotification: Codable {
    let threadID: UUID
    let participantName: String
    let currentTime: Double
    let isPlaying: Bool
    let timestamp: Date
}

// 投票通知用
struct VoteNotification: Codable {
    let threadID: UUID
    let participantName: String
    let vote: Bool // true: 賛成, false: 反対
    let timestamp: Date
}

@MainActor
class MultipeerManager: NSObject, ObservableObject {
    private let serviceType = "kairanban-p2p"
    nonisolated(unsafe) let myPeerID: MCPeerID
    nonisolated(unsafe) let session: MCSession
    nonisolated(unsafe) let advertiser: MCNearbyServiceAdvertiser
    nonisolated(unsafe) let browser: MCNearbyServiceBrowser
    
    @Published var connectedPeers: [MCPeerID] = []
    @Published var receivedMessages: [Message] = []
    @Published var threads: [Thread] = []
    @Published var unverifiedMessageCount: Int = 0
    
    // 待機中のユーザー（スレッドID -> ユーザー名のセット）
    @Published var typingUsers: [UUID: Set<String>] = [:]
    
    // ウォッチパーティー状態（スレッドID -> 状態）
    @Published var watchPartyStates: [UUID: WatchPartyState] = [:]
    
    // 投票状態（スレッドID -> ユーザー名 -> 投票）
    @Published var votes: [UUID: [String: Bool]] = [:]
    
    // タイピング状態のタイムスタンプ（タイムアウト用）
    private var typingTimestamps: [UUID: [String: Date]] = [:]
    
    // 空室スレッド削除用タイマー
    private var emptyThreadCleanupTimer: Timer?
    
    // タイピング状態クリーンアップ用タイマー
    private var typingCleanupTimer: Timer?
    
    override init() {
        myPeerID = MCPeerID(displayName: UIDevice.current.name)
        session = MCSession(peer: myPeerID, securityIdentity: nil, encryptionPreference: .required)
        advertiser = MCNearbyServiceAdvertiser(peer: myPeerID, discoveryInfo: nil, serviceType: serviceType)
        browser = MCNearbyServiceBrowser(peer: myPeerID, serviceType: serviceType)
        
        super.init()
        
        session.delegate = self
        advertiser.delegate = self
        browser.delegate = self
        
        // サンプルスレッドなし
        threads = []
        
        // 空室スレッド削除タイマー開始
        startEmptyThreadCleanupTimer()
        
        // タイピング状態クリーンアップタイマー開始
        startTypingCleanupTimer()
    }
    
    // MARK: - スレッド作成
    
    func createThread(title: String, category: ThreadCategory) {
        let deviceName = myPeerID.displayName
        let newThread = Thread(id: UUID(), title: title, category: category, messages: [], participants: [deviceName], createdAt: Date())
        threads.append(newThread)
        
        if let data = try? JSONEncoder().encode(newThread) {
            sendDataToAllPeers(data)
        }
        
        StorageManager.shared.saveThread(newThread)
        print("📝 スレッド作成: \(title)")
    }
    
    // MARK: - スレッド参加
    
    func joinThread(_ threadID: UUID) {
        guard let threadIndex = threads.firstIndex(where: { $0.id == threadID }) else { return }
        
        let deviceName = myPeerID.displayName
        
        if !threads[threadIndex].participants.contains(deviceName) {
            threads[threadIndex].participants.append(deviceName)
            threads[threadIndex].lastUpdate = Date()
            
            let notification = ThreadJoinNotification(threadID: threadID, participantName: deviceName, timestamp: Date())
            if let data = try? JSONEncoder().encode(notification) {
                sendDataToAllPeers(data)
            }
            
            StorageManager.shared.saveThread(threads[threadIndex])
            print("👋 スレッド参加: \(threads[threadIndex].title) - \(deviceName)")
        }
    }
    
    // MARK: - 待機状態の送信
    
    func sendTypingStatus(threadID: UUID, isTyping: Bool) {
        let deviceName = myPeerID.displayName
        let notification = TypingStatusNotification(
            threadID: threadID,
            participantName: deviceName,
            isTyping: isTyping,
            timestamp: Date()
        )
        
        // ローカルの状態を更新
        if isTyping {
            if typingUsers[threadID] == nil {
                typingUsers[threadID] = []
            }
            typingUsers[threadID]?.insert(deviceName)
            
            // タイムスタンプを記録
            if typingTimestamps[threadID] == nil {
                typingTimestamps[threadID] = [:]
            }
            typingTimestamps[threadID]?[deviceName] = Date()
        } else {
            typingUsers[threadID]?.remove(deviceName)
            typingTimestamps[threadID]?.removeValue(forKey: deviceName)
        }
        
        // P2Pで送信
        if let data = try? JSONEncoder().encode(notification) {
            sendDataToAllPeers(data)
        }
    }
    
    // MARK: - タイピング状態クリーンアップ
    
    private func startTypingCleanupTimer() {
        // タイマー頻度を10秒に変更（5秒→10秒でCPU負荷を削減）
        typingCleanupTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { _ in
            Task { @MainActor [weak self] in
                self?.cleanupTypingStatus()
            }
        }
    }
    
    private func cleanupTypingStatus() {
        let now = Date()
        let timeout: TimeInterval = 30.0 // 30秒でタイムアウト
        
        // 変更があったスレッドのみ処理（コピーを作成してから削除）
        var threadsToCleanup: [UUID] = []
        for (threadID, timestamps) in typingTimestamps {
            for (deviceName, timestamp) in timestamps {
                if now.timeIntervalSince(timestamp) > timeout {
                    threadsToCleanup.append(threadID)
                    break // このスレッドにタイムアウトがあることが分かれば十分
                }
            }
        }
        
        // タイムアウトしたもののみ削除
        for threadID in threadsToCleanup {
            if let timestamps = typingTimestamps[threadID] {
                for (deviceName, timestamp) in timestamps {
                    if now.timeIntervalSince(timestamp) > timeout {
                        typingUsers[threadID]?.remove(deviceName)
                        typingTimestamps[threadID]?.removeValue(forKey: deviceName)
                        print("⏰ タイピング状態タイムアウト: \(deviceName)")
                    }
                }
                // 空になった辞書エントリを削除
                if typingTimestamps[threadID]?.isEmpty == true {
                    typingTimestamps.removeValue(forKey: threadID)
                    typingUsers.removeValue(forKey: threadID)
                }
            }
        }
    }
    
    // MARK: - スレッド同期
    
    func syncThreadsToPeer(_ peerID: MCPeerID) {
        for thread in threads {
            if let data = try? JSONEncoder().encode(thread) {
                do {
                    try session.send(data, toPeers: [peerID], with: .reliable)
                    print("📤 スレッド同期: \(thread.title) → \(peerID.displayName)")
                } catch {
                    print("❌ スレッド同期エラー: \(error)")
                }
            }
        }
    }
    
    // MARK: - 空室スレッド自動削除
    
    private func startEmptyThreadCleanupTimer() {
        // タイマー頻度を60秒に変更（30秒→60秒でCPU負荷を削減）
        emptyThreadCleanupTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor [weak self] in
                self?.cleanupEmptyThreads()
            }
        }
    }
    
    private func cleanupEmptyThreads() {
        let now = Date()
        threads.removeAll { thread in
            if thread.messages.isEmpty {
                let elapsed = now.timeIntervalSince(thread.createdAt)
                if elapsed > 60 {
                    print("🗑️ 空室スレッド削除: \(thread.title)")
                    return true
                }
            }
            if thread.isExpired {
                print("🗑️ 期限切れスレッド削除: \(thread.title)")
                return true
            }
            return false
        }
    }
    
    func getStorageStatistics() -> StorageStatistics {
        StorageStatistics(
            totalThreads: threads.count,
            totalMessages: threads.reduce(0) { $0 + $1.messages.count },
            verifiedMessages: 0,
            emergencyMessages: 0
        )
    }

    func getMyPublicKey() -> String {
        CryptoManager.shared.getPublicKeyString()
    }
    
    // メッセージ昇格機能
    func escalateMessage(_ messageID: UUID, in threadID: UUID, to priority: MessagePriority) {
        guard let threadIndex = threads.firstIndex(where: { $0.id == threadID }) else { return }
        guard let messageIndex = threads[threadIndex].messages.firstIndex(where: { $0.id == messageID }) else { return }
        
        // メッセージの優先度を更新
        threads[threadIndex].messages[messageIndex].priority = priority
        
        // TTLを優先度に応じて更新
        let ttl = getTTL(for: priority)
        threads[threadIndex].messages[messageIndex].expiresAt = Date().addingTimeInterval(ttl)
        
        // 昇格情報をP2Pで送信
        let escalation = MessageEscalation(
            messageID: messageID,
            threadID: threadID,
            priority: priority,
            timestamp: Date()
        )
        
        sendEscalation(escalation)
        
        print("📈 メッセージを昇格: \(priority.rawValue)")
    }
    
    // メッセージ送信機能
    func sendMessage(_ content: String, to threadID: UUID, priority: MessagePriority = .normal) {
        guard let threadIndex = threads.firstIndex(where: { $0.id == threadID }) else { return }
        
        let message = Message(
            id: UUID(),
            content: content,
            timestamp: Date(),
            senderID: myPeerID.displayName,
            threadID: threadID,
            signature: CryptoManager.shared.signMessage(content),
            publicKey: CryptoManager.shared.publicKey.rawRepresentation,
            isVerified: true,
            priority: priority,
            expiresAt: Date().addingTimeInterval(getTTL(for: priority))
        )
        
        // ローカルに追加
        threads[threadIndex].messages.append(message)
        threads[threadIndex].lastUpdate = Date()
        
        // P2Pで送信
        sendMessageToAllPeers(message)
        
        // ストレージに保存
        StorageManager.shared.saveMessage(message, to: threadID)
        StorageManager.shared.saveThread(threads[threadIndex])
        
        print("📤 メッセージ送信: \(content)")
    }
    
    private func getTTL(for priority: MessagePriority) -> TimeInterval {
        switch priority {
        case .emergency: return 24 * 3600  // 24時間
        case .high: return 6 * 3600        // 6時間
        case .normal: return 15 * 60       // 15分
        case .low: return 5 * 60           // 5分
        }
    }
    
    private func sendEscalation(_ escalation: MessageEscalation) {
        guard let data = try? JSONEncoder().encode(escalation) else { return }
        sendDataToAllPeers(data)
    }
    
    private func sendMessageToAllPeers(_ message: Message) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        sendDataToAllPeers(data)
    }
    
    private func sendDataToAllPeers(_ data: Data) {
        guard !session.connectedPeers.isEmpty else { return }
        
        do {
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)
        } catch {
            print("❌ データ送信エラー: \(error)")
        }
    }
    
    func startAdvertising() {
        advertiser.startAdvertisingPeer()
    }
    
    func startBrowsing() {
        browser.startBrowsingForPeers()
    }
    
    func stopAll() {
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
        emptyThreadCleanupTimer?.invalidate()
        typingCleanupTimer?.invalidate()
    }
    
    // MARK: - 通報機能
    
    func reportUser(_ report: UserReport) {
        // 通報をローカルに保存（将来的にサーバーに送信する場合の準備）
        // 現在はP2Pで他のピアに通知しない（プライバシー保護のため）
        print("🚨 ユーザーを通報: \(report.reportedDeviceName) - 理由: \(report.reportReason.rawValue)")
        
        // 通報をストレージに保存（実装が必要な場合は追加）
        // StorageManager.shared.saveReport(report)
    }
    
    // MARK: - 参加者リストの取得（接続中のピアと統合）
    
    // 接続中のピア名セットをキャッシュ（connectedPeersが変更された時のみ更新）
    private var cachedConnectedNames: Set<String> = []
    private var lastConnectedPeersCount: Int = 0
    
    func getActiveParticipants(for threadID: UUID) -> [String] {
        guard let thread = threads.first(where: { $0.id == threadID }) else { return [] }
        
        // 接続中のピア数が変わった時のみキャッシュを更新
        if connectedPeers.count != lastConnectedPeersCount {
            cachedConnectedNames = Set(connectedPeers.map { $0.displayName })
            lastConnectedPeersCount = connectedPeers.count
        }
        
        // スレッドの参加者と接続中のピアの両方に含まれるユーザーのみを返す
        let activeParticipants = thread.participants.filter { participant in
            cachedConnectedNames.contains(participant) || participant == myPeerID.displayName
        }
        
        return activeParticipants
    }
    
    // MARK: - フレンド機能のP2P送信
    
    func sendFriendRequestData(_ data: Data, to deviceName: String) {
        guard let peer = connectedPeers.first(where: { $0.displayName == deviceName }) else {
            print("⚠️ フレンドリクエスト送信先が見つかりません: \(deviceName)")
            return
        }
        
        do {
            try session.send(data, toPeers: [peer], with: .reliable)
            print("📤 フレンドリクエスト送信成功: \(deviceName)")
        } catch {
            print("❌ フレンドリクエスト送信エラー: \(error)")
        }
    }
    
    func sendProximityCallData(_ data: Data, to deviceName: String) {
        guard let peer = connectedPeers.first(where: { $0.displayName == deviceName }) else {
            print("⚠️ 近接呼び出し送信先が見つかりません: \(deviceName)")
            return
        }
        
        do {
            try session.send(data, toPeers: [peer], with: .reliable)
            print("📞 近接呼び出し送信成功: \(deviceName)")
        } catch {
            print("❌ 近接呼び出し送信エラー: \(error)")
        }
    }
    
    // MARK: - 広告機能のP2P送信
    
    func sendAdvertisement(_ advertisement: Advertisement) {
        guard let data = try? JSONEncoder().encode(advertisement) else {
            print("❌ 広告エンコードエラー")
            return
        }
        sendDataToAllPeers(data)
        print("📢 広告を送信: \(advertisement.title)")
    }
    
    func sendAdBoost(_ boost: AdBoost) {
        guard let data = try? JSONEncoder().encode(boost) else {
            print("❌ 広告ブーストエンコードエラー")
            return
        }
        sendDataToAllPeers(data)
        print("📣 広告ブーストを送信: \(boost.advertisementID)")
    }
    
    // MARK: - ウォッチパーティー機能
    
    func sendWatchPartyState(threadID: UUID, currentTime: Double, isPlaying: Bool) {
        let notification = WatchPartyStateNotification(
            threadID: threadID,
            participantName: myPeerID.displayName,
            currentTime: currentTime,
            isPlaying: isPlaying,
            timestamp: Date()
        )
        
        guard let data = try? JSONEncoder().encode(notification) else {
            print("❌ ウォッチパーティー状態エンコードエラー")
            return
        }
        
        sendDataToAllPeers(data)
        
        // ローカル状態を更新
        watchPartyStates[threadID] = WatchPartyState(
            currentTime: currentTime,
            isPlaying: isPlaying,
            lastUpdated: Date()
        )
        
        print("🎬 ウォッチパーティー状態を送信: スレッド\(threadID), 時間\(Int(currentTime))秒, 再生中: \(isPlaying)")
    }
    
    // MARK: - 投票機能
    
    func sendVote(threadID: UUID, vote: Bool) {
        let notification = VoteNotification(
            threadID: threadID,
            participantName: myPeerID.displayName,
            vote: vote,
            timestamp: Date()
        )
        
        guard let data = try? JSONEncoder().encode(notification) else {
            print("❌ 投票エンコードエラー")
            return
        }
        
        sendDataToAllPeers(data)
        
        // ローカル状態を更新
        if votes[threadID] == nil {
            votes[threadID] = [:]
        }
        votes[threadID]?[myPeerID.displayName] = vote
        
        print("🗳️ 投票を送信: スレッド\(threadID), \(vote ? "賛成" : "反対")")
    }
}

// MARK: - ウォッチパーティー状態モデル

struct WatchPartyState {
    var currentTime: Double
    var isPlaying: Bool
    var lastUpdated: Date
}

// MARK: - MCSessionDelegate
extension MultipeerManager: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            let previousPeers = Set(self.connectedPeers.map { $0.displayName })
            self.connectedPeers = session.connectedPeers
            let currentPeers = Set(self.connectedPeers.map { $0.displayName })
            
            // 切断されたピアを検出
            let disconnectedPeers = previousPeers.subtracting(currentPeers)
            
            // 切断されたピアをすべてのスレッドから削除
            for disconnectedName in disconnectedPeers {
                for threadIndex in self.threads.indices {
                    if let participantIndex = self.threads[threadIndex].participants.firstIndex(of: disconnectedName) {
                        self.threads[threadIndex].participants.remove(at: participantIndex)
                        self.threads[threadIndex].lastUpdate = Date()
                        StorageManager.shared.saveThread(self.threads[threadIndex])
                        print("👋 参加者を削除: \(disconnectedName) (接続切断)")
                    }
                    
                    // タイピング状態も削除
                    self.typingUsers[self.threads[threadIndex].id]?.remove(disconnectedName)
                    self.typingTimestamps[self.threads[threadIndex].id]?.removeValue(forKey: disconnectedName)
                }
            }
            
            // 新しいピアが接続したら既存スレッドを同期
            if state == .connected {
                print("🔗 ピア接続: \(peerID.displayName)")
                self.syncThreadsToPeer(peerID)
            }
        }
    }
    
    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in
            // データの先頭バイトでメッセージタイプを判定（軽量化）
            // ただし、JSONの構造上、最初の数バイトで判定するのは難しいため、
            // デコード順序を最頻出順に変更して早期リターンを最適化
            
            // 待機状態通知を試行（最も頻繁に送信される）
            if let typingNotification = try? JSONDecoder().decode(TypingStatusNotification.self, from: data) {
                if typingNotification.isTyping {
                    if self.typingUsers[typingNotification.threadID] == nil {
                        self.typingUsers[typingNotification.threadID] = []
                    }
                    self.typingUsers[typingNotification.threadID]?.insert(typingNotification.participantName)
                    
                    // タイムスタンプを記録
                    if self.typingTimestamps[typingNotification.threadID] == nil {
                        self.typingTimestamps[typingNotification.threadID] = [:]
                    }
                    self.typingTimestamps[typingNotification.threadID]?[typingNotification.participantName] = Date()
                } else {
                    self.typingUsers[typingNotification.threadID]?.remove(typingNotification.participantName)
                    self.typingTimestamps[typingNotification.threadID]?.removeValue(forKey: typingNotification.participantName)
                }
                print("⌨️ 待機状態受信: \(typingNotification.participantName) - \(typingNotification.isTyping ? "入力中" : "入力終了")")
                return
            }
            
            // スレッド参加通知を試行
            if let joinNotification = try? JSONDecoder().decode(ThreadJoinNotification.self, from: data) {
                if let threadIndex = self.threads.firstIndex(where: { $0.id == joinNotification.threadID }) {
                    if !self.threads[threadIndex].participants.contains(joinNotification.participantName) {
                        self.threads[threadIndex].participants.append(joinNotification.participantName)
                        self.threads[threadIndex].lastUpdate = Date()
                        StorageManager.shared.saveThread(self.threads[threadIndex])
                        print("👋 参加通知受信: \(joinNotification.participantName) → \(self.threads[threadIndex].title)")
                    }
                }
                return
            }
            
            // 広告を試行
            if let advertisement = try? JSONDecoder().decode(Advertisement.self, from: data) {
                AdvertisementManager.shared.receiveAdvertisement(advertisement)
                return
            }
            
            // 広告ブーストを試行
            if let adBoost = try? JSONDecoder().decode(AdBoost.self, from: data) {
                AdvertisementManager.shared.receiveBoost(adBoost)
                return
            }
            
            // スレッド受信を試行
            // スレッド受信を試行
            if let receivedThread = try? JSONDecoder().decode(Thread.self, from: data) {
                if let existingIndex = self.threads.firstIndex(where: { $0.id == receivedThread.id }) {
                    // 既存スレッドがある場合、メッセージと参加者をマージ
                    let existingThread = self.threads[existingIndex]
                    
                    // メッセージをマージ
                    for msg in receivedThread.messages {
                        if !existingThread.messages.contains(where: { $0.id == msg.id }) {
                            self.threads[existingIndex].messages.append(msg)
                        }
                    }
                    
                    // 参加者をマージ
                    for participant in receivedThread.participants {
                        if !self.threads[existingIndex].participants.contains(participant) {
                            self.threads[existingIndex].participants.append(participant)
                        }
                    }
                    
                    // createdAtは古い方を採用
                    if receivedThread.createdAt < existingThread.createdAt {
                        self.threads[existingIndex].createdAt = receivedThread.createdAt
                    }
                    
                    self.threads[existingIndex].lastUpdate = Date()
                    StorageManager.shared.saveThread(self.threads[existingIndex])
                    print("📥 スレッド更新: \(receivedThread.title)")
                } else {
                    // 新規スレッド
                    self.threads.append(receivedThread)
                    StorageManager.shared.saveThread(receivedThread)
                    print("📥 スレッド受信: \(receivedThread.title)")
                }
                return
            }
            
            // フレンドリクエストを試行
            if let friendRequest = try? JSONDecoder().decode(FriendRequest.self, from: data) {
                FriendManager.shared.receiveFriendRequest(friendRequest)
                return
            }
            
            // 近接呼び出しを試行
            if let proximityCall = try? JSONDecoder().decode(ProximityCall.self, from: data) {
                FriendManager.shared.receiveProximityCall(proximityCall)
                return
            }
            
            // メッセージ受信処理（2番目に頻繁）
            if let message = try? JSONDecoder().decode(Message.self, from: data) {
                // スレッドに追加
                if let threadIndex = self.threads.firstIndex(where: { $0.id == message.threadID }) {
                    // 重複チェック
                    if !self.threads[threadIndex].messages.contains(where: { $0.id == message.id }) {
                        self.threads[threadIndex].messages.append(message)
                        self.threads[threadIndex].lastUpdate = Date()
                        
                        // ストレージに保存
                        StorageManager.shared.saveMessage(message, to: message.threadID)
                        StorageManager.shared.saveThread(self.threads[threadIndex])
                        
                        print("📥 メッセージ受信: \(message.content)")
                    }
                }
                
                self.receivedMessages.append(message)
                return
            }
            
            // メッセージ昇格を試行
            if let escalation = try? JSONDecoder().decode(MessageEscalation.self, from: data) {
                handleMessageEscalation(escalation)
                return
            }
            
            // ウォッチパーティー状態を試行
            if let watchPartyState = try? JSONDecoder().decode(WatchPartyStateNotification.self, from: data) {
                self.watchPartyStates[watchPartyState.threadID] = WatchPartyState(
                    currentTime: watchPartyState.currentTime,
                    isPlaying: watchPartyState.isPlaying,
                    lastUpdated: watchPartyState.timestamp
                )
                print("🎬 ウォッチパーティー状態受信: \(watchPartyState.participantName) - 時間\(Int(watchPartyState.currentTime))秒, 再生中: \(watchPartyState.isPlaying)")
                return
            }
            
            // 投票を試行
            if let vote = try? JSONDecoder().decode(VoteNotification.self, from: data) {
                if self.votes[vote.threadID] == nil {
                    self.votes[vote.threadID] = [:]
                }
                self.votes[vote.threadID]?[vote.participantName] = vote.vote
                print("🗳️ 投票受信: \(vote.participantName) - \(vote.vote ? "賛成" : "反対")")
                return
            }
        }
    }
    
    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {
    }
    
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {
    }
    
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {
    }
}

extension MultipeerManager {
    func handleMessageEscalation(_ escalation: MessageEscalation) {
        guard let threadIndex = threads.firstIndex(where: { $0.id == escalation.threadID }) else { return }
        guard let messageIndex = threads[threadIndex].messages.firstIndex(where: { $0.id == escalation.messageID }) else { return }
        
        // メッセージの優先度を更新
        threads[threadIndex].messages[messageIndex].priority = escalation.priority
        
        // TTLを優先度に応じて更新
        let ttl = getTTL(for: escalation.priority)
        threads[threadIndex].messages[messageIndex].expiresAt = Date().addingTimeInterval(ttl)
        
        // ストレージに保存
        StorageManager.shared.saveMessage(threads[threadIndex].messages[messageIndex], to: escalation.threadID)
        
        print("📥 メッセージ昇格を受信: \(escalation.priority.rawValue)")
    }
}

// MARK: - MCNearbyServiceAdvertiserDelegate
extension MultipeerManager: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        invitationHandler(true, self.session)
    }
}

// MARK: - MCNearbyServiceBrowserDelegate
extension MultipeerManager: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String : String]?) {
        browser.invitePeer(peerID, to: self.session, withContext: nil, timeout: 10)
    }
    
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
    }
}
