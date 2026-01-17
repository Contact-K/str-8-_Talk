import MultipeerConnectivity
import Combine
import CryptoKit
import UIKit
import SwiftUI

// MARK: - Shared Structs (通信用データモデル)

struct TypingStatusNotification: Codable {
    let threadID: UUID
    let participantName: String
    let isTyping: Bool
}

struct VoteNotification: Codable {
    let threadID: UUID
    let participantName: String
    let vote: Bool
    let type: String
}

struct ThreadJoinNotification: Codable {
    let threadID: UUID
    let participantName: String
    let isJoining: Bool  // true: 参加, false: 離脱
}

struct P2PPacket: Codable {
    let type: String
    let payload: Data
}

struct ThreadCreateData: Codable {
    let id: UUID; let title: String; let content: String
    let category: String; let author: String; let timestamp: Date
}

struct ThreadSyncData: Codable {
    let threads: [ThreadSummary]
}

struct ThreadSummary: Codable {
    let id: UUID
    let title: String
    let category: String
    let author: String
    let createdAt: Date
    let lastUpdate: Date
    let messageCount: Int
    let participants: [String]
}

// MARK: - MultipeerManager クラス定義

@MainActor
class MultipeerManager: NSObject, ObservableObject {

    private let serviceType = "151Etransfer"

    nonisolated(unsafe) let myPeerID: MCPeerID
    nonisolated(unsafe) let session: MCSession
    nonisolated(unsafe) let advertiser: MCNearbyServiceAdvertiser
    nonisolated(unsafe) let browser: MCNearbyServiceBrowser

    @Published var isRunning: Bool = false
    @Published var connectedPeers: [MCPeerID] = []
    @Published var debugLog: [String] = []
    @Published var threads: [Thread] = []
    @Published var typingUsers: [UUID: Set<String>] = [:] // スレッドID -> タイピング中のユーザー

    private let sessionKey = SymmetricKey(size: .bits256)
    private var processedMessageIDs: Set<UUID> = [] // 重複防止用キャッシュ
    private let maxProcessedMessages = 1000 // キャッシュの最大サイズ
    private var syncTimer: Timer? // 定期同期タイマー
    private var processedThreadIDs: Set<UUID> = [] // 受信済みスレッドID（重複防止）
    
    override init() {
        let deviceName = UIDevice.current.name
        let peerID = MCPeerID(displayName: deviceName)
        self.myPeerID = peerID
        
        self.session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        self.advertiser = MCNearbyServiceAdvertiser(peer: peerID, discoveryInfo: nil, serviceType: serviceType)
        self.browser = MCNearbyServiceBrowser(peer: peerID, serviceType: serviceType)
        
        super.init()
        
        self.session.delegate = self
        self.advertiser.delegate = self
        self.browser.delegate = self
    }
    
    // MARK: - 通信制御
    
    func start() {
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
        isRunning = true
        addLog("🚀 通信開始")
        startSyncTimer()
    }

    func stop() {
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
        isRunning = false
        stopSyncTimer()
        addLog("🛑 通信停止")
    }

    // MARK: - 定期同期タイマー

    private func startSyncTimer() {
        stopSyncTimer()
        syncTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.periodicSync()
            }
        }
        addLog("⏰ 定期同期タイマー開始（5秒間隔）")
    }

    private func stopSyncTimer() {
        syncTimer?.invalidate()
        syncTimer = nil
    }

    private func periodicSync() {
        // 参加者がいないスレッドを1分後に削除
        cleanupEmptyThreads()

        guard !session.connectedPeers.isEmpty else { return }
        // 接続中の全ピアにスレッド一覧を送信
        for peer in session.connectedPeers {
            sendThreadListSync(to: peer)
        }
    }

    /// 参加者が1分以上いないスレッドを削除
    private func cleanupEmptyThreads() {
        let threadsToRemove = threads.filter { $0.shouldBeDeleted }

        for thread in threadsToRemove {
            addLog("🗑️ 参加者なしスレッド削除: \(thread.title)")
        }

        if !threadsToRemove.isEmpty {
            threads.removeAll { thread in
                threadsToRemove.contains { $0.id == thread.id }
            }
        }
    }
    
    func forceReconnect() {
        stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.start() }
        addLog("🔄 再接続")
    }
    
    private func addLog(_ message: String) {
        debugLog.append(message)
        if debugLog.count > 50 { debugLog.removeFirst() }
        print("[P2P] \(message)")
    }
    
    // MARK: - データ送信

    func sendSecureData(payload: Data, type: String) {
        sendSecureDataWithRetry(payload: payload, type: type, maxRetries: 3)
    }

    private func sendSecureDataWithRetry(payload: Data, type: String, maxRetries: Int, attempt: Int = 0) {
        guard !session.connectedPeers.isEmpty else {
            addLog("⚠️ 接続ピアがありません（タイプ: \(type)）")
            return
        }

        do {
            // 注: 暗号化は各デバイスでキーが異なるため一時的に無効化
            // MCSessionの暗号化（encryptionPreference: .required）を使用
            let packet = P2PPacket(type: type, payload: payload)
            let dataToSend = try JSONEncoder().encode(packet)

            try session.send(dataToSend, toPeers: session.connectedPeers, with: .reliable)
            addLog("✅ 送信成功（タイプ: \(type)）")
        } catch {
            addLog("送信エラー（試行 \(attempt + 1)/\(maxRetries)）: \(error.localizedDescription)")

            // リトライロジック（エクスポネンシャルバックオフ）
            if attempt < maxRetries - 1 {
                let delay = Double(attempt + 1) * 0.5
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.sendSecureDataWithRetry(payload: payload, type: type, maxRetries: maxRetries, attempt: attempt + 1)
                }
            } else {
                addLog("❌ 送信失敗（タイプ: \(type)）- 最大リトライ回数に達しました")
            }
        }
    }

    // 起動時にローカルストレージからスレッドを読み込む
    @MainActor
    func loadThreadsFromStorage() {
        let storedThreads = StorageManager.shared.fetchThreads()
        for thread in storedThreads {
            if !self.threads.contains(where: { $0.id == thread.id }) {
                self.threads.append(thread)
            }
        }
        // 最新順にソート
        self.threads.sort { $0.lastUpdate > $1.lastUpdate }
        addLog("📂 ストレージから \(storedThreads.count) 件のスレッドを読み込みました")
    }
}

// MARK: - MCSessionDelegate

extension MultipeerManager: MCSessionDelegate {
    
    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in
            do {
                let packet = try JSONDecoder().decode(P2PPacket.self, from: data)

                // 暗号化は無効化（MCSessionの暗号化を使用）
                let finalData = packet.payload
                
                switch packet.type {
                case "message":
                    if let msg = try? JSONDecoder().decode(Message.self, from: finalData) {
                        print("📩 メッセージデータ受信: \(msg.content)")

                        // 重複チェック
                        if self.processedMessageIDs.contains(msg.id) {
                            print("⏭️ 重複メッセージをスキップ: \(msg.id)")
                            return
                        }

                        // キャッシュに追加（上限管理）
                        self.processedMessageIDs.insert(msg.id)
                        if self.processedMessageIDs.count > self.maxProcessedMessages {
                            self.processedMessageIDs.removeFirst()
                        }

                        // メッセージから匿名名を抽出してキャッシュ
                        // フォーマット: [N:匿名名] メッセージ内容
                        if let range = msg.content.range(of: "] "),
                           msg.content.hasPrefix("[N:") {
                            let prefix = msg.content[..<range.lowerBound]
                            let anonymousName = String(prefix.dropFirst(3))
                            UserProfileManager.shared.cacheAnonymousName(for: msg.senderID, anonymousName: anonymousName)
                        }

                        // メインスレッドでデータを更新
                        if let index = self.threads.firstIndex(where: { $0.id == msg.threadID }) {
                            // 既存メッセージの重複チェック
                            if !self.threads[index].messages.contains(where: { $0.id == msg.id }) {
                                self.threads[index].messages.append(msg)
                                self.threads[index].lastUpdate = msg.timestamp
                                // 参加者を自動追加
                                self.threads[index].addParticipant(msg.senderID)
                                print("✅ リスト更新完了: 現在 \(self.threads[index].messages.count) 件")
                                // 受信メッセージは自動保存しない（ユーザーが明示的に保存するまで）
                            }
                        } else {
                            print("⚠️ 対象のスレッドが見つかりません: ID \(msg.threadID)")
                        }
                    }

                case "create_thread":
                    if let data = try? JSONDecoder().decode(ThreadCreateData.self, from: finalData) {
                        print("🆕 スレッドデータ受信: \(data.title) from \(data.author)")
                        // 重複チェック
                        if !self.threads.contains(where: { $0.id == data.id }) {
                            let catEnum = ThreadCategory(rawValue: data.category) ?? .normal
                            // 空メッセージは追加しない
                            let newThread = Thread(
                                id: data.id,
                                title: data.title,
                                category: catEnum,
                                messages: [],
                                createdAt: data.timestamp,
                                lastUpdate: data.timestamp,
                                participants: [data.author]
                            )
                            self.threads.insert(newThread, at: 0)
                            print("✅ スレッドリストに追加しました: \(data.title)")
                            // 受信スレッドは自動保存しない（ユーザーが明示的に保存するまで）
                        } else {
                            print("⏭️ 重複スレッドをスキップ: \(data.id)")
                        }
                    }
                    
                case "vote":
                    if let vote = try? JSONDecoder().decode(VoteNotification.self, from: finalData) {
                        NotificationCenter.default.post(name: .voteEvent, object: nil, userInfo: ["note": vote])
                    }

                case "thread_join":
                    if let joinNotif = try? JSONDecoder().decode(ThreadJoinNotification.self, from: finalData) {
                        print("👤 参加通知受信: \(joinNotif.participantName) \(joinNotif.isJoining ? "参加" : "離脱")")
                        if let index = self.threads.firstIndex(where: { $0.id == joinNotif.threadID }) {
                            if joinNotif.isJoining {
                                self.threads[index].addParticipant(joinNotif.participantName)
                            } else {
                                // 離脱時は参加者リストから削除
                                self.threads[index].removeParticipant(joinNotif.participantName)
                            }
                            // 参加者更新イベントを通知
                            NotificationCenter.default.post(
                                name: Notification.Name("ThreadParticipantsUpdated"),
                                object: nil,
                                userInfo: ["threadID": joinNotif.threadID, "participants": self.threads[index].participants]
                            )
                        }
                    }

                case "typing":
                    if let status = try? JSONDecoder().decode(TypingStatusNotification.self, from: finalData) {
                        NotificationCenter.default.post(name: Notification.Name("DidReceiveTypingState"), object: nil, userInfo: ["status": status])
                    }

                case "media_request":
                    if let request = try? JSONDecoder().decode(MediaRequest.self, from: finalData) {
                        print("📨 メディアリクエスト受信: \(request.mediaID)")
                        self.handleMediaRequest(request, from: peerID)
                    }

                case "thread_sync":
                    if let syncData = try? JSONDecoder().decode(ThreadSyncData.self, from: finalData) {
                        print("📋 スレッド同期受信: \(syncData.threads.count)件")
                        self.handleThreadSync(syncData, from: peerID)
                    }

                case "thread_request":
                    // 特定スレッドの詳細をリクエストされた
                    if let threadID = try? JSONDecoder().decode(UUID.self, from: finalData) {
                        print("📥 スレッド詳細リクエスト: \(threadID)")
                        self.sendThreadDetail(threadID, to: peerID)
                    }

                case "thread_detail":
                    // スレッドの完全なデータを受信
                    if let thread = try? JSONDecoder().decode(Thread.self, from: finalData) {
                        print("📦 スレッド詳細受信: \(thread.title)")
                        self.mergeThread(thread)
                    }

                case "friend_request":
                    // 簡易フレンド申請を受信
                    if let reqDict = try? JSONDecoder().decode([String: String].self, from: finalData),
                       let target = reqDict["target"],
                       target == UIDevice.current.name {
                        print("📨 フレンド申請受信: \(peerID.displayName) → \(target)")
                        NotificationCenter.default.post(
                            name: Notification.Name("DidReceiveFriendRequest"),
                            object: nil,
                            userInfo: ["senderName": peerID.displayName]
                        )
                    }

                case "friend_request_data":
                    // 詳細フレンド申請データを受信
                    if let request = try? JSONDecoder().decode(FriendRequest.self, from: finalData) {
                        print("📨 フレンド申請データ受信: \(request.senderDeviceName)")
                        FriendManager.shared.receiveFriendRequest(request)
                    }

                case "direct_message":
                    // ダイレクトメッセージを受信
                    if let message = try? JSONDecoder().decode(DirectMessage.self, from: finalData) {
                        print("📨 ダイレクトメッセージ受信: \(message.senderDeviceName)")
                        DirectChatManager.shared.receiveMessage(message)
                    }

                case "proximity_call":
                    // 近接呼び出しを受信
                    if let call = try? JSONDecoder().decode(ProximityCall.self, from: finalData) {
                        print("📞 近接呼び出し受信: \(call.callerDeviceName)")
                        FriendManager.shared.receiveProximityCall(call)
                    } else if let response = try? JSONDecoder().decode(ProximityCallResponse.self, from: finalData) {
                        print("📞 近接呼び出し応答受信: \(response.responderDeviceName)")
                        FriendManager.shared.receiveProximityCallResponse(response)
                    }

                case "ad_boost":
                    if let boost = try? JSONDecoder().decode(AdBoost.self, from: finalData) {
                        print("📢 ブースト受信: \(boost.advertisementID)")
                        Task { @MainActor in
                            AdvertisementManager.shared.receiveBoost(boost)
                        }
                    }

                case "advertisement":
                    if let ad = try? JSONDecoder().decode(Advertisement.self, from: finalData) {
                        print("📢 広告受信: \(ad.title)")
                        Task { @MainActor in
                            AdvertisementManager.shared.receiveAdvertisement(ad)
                        }
                    }

                case "profile_update":
                    if let profile = try? JSONDecoder().decode(UserProfile.self, from: finalData) {
                        print("👤 プロフィール受信: \(profile.displayName)")
                        Task { @MainActor in
                            UserProfileManager.shared.receiveProfile(profile)
                        }
                    }

                default:
                    break
                }
            } catch {
                print("受信パケットエラー: \(error)")
            }
        }
    }
    
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            switch state {
            case .connected:
                if !connectedPeers.contains(peerID) { connectedPeers.append(peerID) }
                addLog("🟢 接続確立: \(peerID.displayName)")
                // 接続時にスレッド一覧を同期（接続安定のため少し待つ）
                // 1秒後、2秒後、5秒後の3回に分けて同期を試みる
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    guard self?.session.connectedPeers.contains(peerID) == true else { return }
                    self?.sendThreadListSync(to: peerID)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    guard self?.session.connectedPeers.contains(peerID) == true else { return }
                    self?.sendThreadListSync(to: peerID)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
                    guard self?.session.connectedPeers.contains(peerID) == true else { return }
                    self?.sendThreadListSync(to: peerID)
                }
            case .notConnected:
                addLog("🔴 接続切断: \(peerID.displayName)")
                if let idx = connectedPeers.firstIndex(of: peerID) { connectedPeers.remove(at: idx) }
            case .connecting:
                addLog("🟡 接続中: \(peerID.displayName)")
            default: break
            }
        }
    }
    
    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}

    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {
        Task { @MainActor in
            self.addLog("📥 リソース受信開始: \(resourceName) from \(peerID.displayName)")

            // Post notification for progress tracking
            NotificationCenter.default.post(
                name: .mediaTransferProgress,
                object: nil,
                userInfo: [
                    "resourceName": resourceName,
                    "progress": progress,
                    "peerID": peerID.displayName,
                    "isReceiving": true
                ]
            )
        }
    }

    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {
        Task { @MainActor in
            if let error = error {
                self.addLog("❌ リソース受信エラー: \(error.localizedDescription)")
                return
            }

            guard let localURL = localURL else {
                self.addLog("⚠️ リソースURLがありません")
                return
            }

            self.addLog("✅ リソース受信完了: \(resourceName)")

            // Parse resource name to get mediaID and type
            // Format: "mediaID_type.extension" (e.g., "UUID_video.mp4")
            let components = resourceName.components(separatedBy: "_")
            guard components.count >= 2,
                  let mediaID = UUID(uuidString: components[0]) else {
                self.addLog("⚠️ リソース名のパースに失敗")
                return
            }

            // Copy file to permanent storage
            let fileExtension = localURL.pathExtension
            if let savedURL = StorageManager.shared.saveMediaFile(
                try! Data(contentsOf: localURL),
                mediaID: mediaID,
                fileExtension: fileExtension
            ) {
                self.addLog("💾 メディアファイル保存: \(savedURL.lastPathComponent)")
            }

            // Post completion notification
            NotificationCenter.default.post(
                name: .mediaTransferComplete,
                object: nil,
                userInfo: [
                    "mediaID": mediaID,
                    "resourceName": resourceName,
                    "localURL": localURL,
                    "peerID": peerID.displayName
                ]
            )
        }
    }
}

// MARK: - Advertiser & Browser Delegate

extension MultipeerManager: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        invitationHandler(true, self.session)
    }
}

extension MultipeerManager: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String : String]?) {
        browser.invitePeer(peerID, to: self.session, withContext: nil, timeout: 10)
    }
    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}
}

// MARK: - Compatibility Extension (View呼び出し用)

extension MultipeerManager {
    
    func startAdvertising() { start() }
    func startBrowsing() { start() }
    func stopAll() { stop() }
    
    // スレッド作成
    func createThread(title: String, content: String = "", category: Any, author: String = "Unknown") {
        let categoryString: String
        if let c = category as? ThreadCategory {
            categoryString = c.rawValue
        } else if let cStr = category as? String {
            categoryString = cStr
        } else {
            categoryString = String(describing: category)
        }

        let newID = UUID()
        let now = Date()

        var catEnum: ThreadCategory = .normal
        if let c = category as? ThreadCategory { catEnum = c }
        else if let cStr = category as? String, let c = ThreadCategory(rawValue: cStr) { catEnum = c }

        // 空メッセージは追加しない - メッセージなしでスレッドを作成
        let localThread = Thread(id: newID, title: title, category: catEnum, messages: [], createdAt: now, lastUpdate: now, participants: [author])

        // ローカルに追加
        self.threads.insert(localThread, at: 0)

        // 自動保存は行わない（ユーザーが明示的にメニューから保存するまで）
        addLog("🆕 スレッド作成: \(title) by \(author)")

        // P2P送信（リトライ付き）
        let packetData = ThreadCreateData(id: newID, title: title, content: content, category: categoryString, author: author, timestamp: now)
        if let encoded = try? JSONEncoder().encode(packetData) {
            sendSecureData(payload: encoded, type: "create_thread")
        }

        // 追加: 作成後1秒後と3秒後にも再送信（接続が不安定な場合の対策）
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self, !self.session.connectedPeers.isEmpty else { return }
            if let encoded = try? JSONEncoder().encode(packetData) {
                self.sendSecureData(payload: encoded, type: "create_thread")
                self.addLog("🔄 スレッド再送信（1秒後）: \(title)")
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self = self, !self.session.connectedPeers.isEmpty else { return }
            if let encoded = try? JSONEncoder().encode(packetData) {
                self.sendSecureData(payload: encoded, type: "create_thread")
                self.addLog("🔄 スレッド再送信（3秒後）: \(title)")
            }
        }
    }
    
    // メッセージ送信 (P2PDebugView対応)
    func sendMessage(to threadID: UUID, content: String) {
        sendMessage(text: content, threadID: threadID, senderName: myPeerID.displayName)
    }
    
    func sendMessage(text: String, threadID: UUID, senderName: String) {
        let newMessage = Message(id: UUID(), content: text, timestamp: Date(), senderID: senderName, threadID: threadID, signature: nil, publicKey: nil, isVerified: false, priority: .normal, expiresAt: nil)
        sendMessage(newMessage)
    }
    
    func sendMessage<T: Encodable>(_ message: T, to peers: [MCPeerID]? = nil) {
        if let encoded = try? JSONEncoder().encode(message) {
            sendSecureData(payload: encoded, type: "message")

            if let msg = message as? Message {
                if let index = self.threads.firstIndex(where: { $0.id == msg.threadID }) {
                    // 重複チェック
                    if !self.threads[index].messages.contains(where: { $0.id == msg.id }) {
                        self.threads[index].messages.append(msg)
                        self.threads[index].lastUpdate = msg.timestamp
                        self.threads[index].addParticipant(msg.senderID)
                        // 自動保存は行わない（ユーザーが明示的に保存するまで）
                    }
                }
            }
        }
    }
    
    func sendVoteEvent(type: Any, to threadID: UUID, user: String, vote: Bool) {
        let typeStr = String(describing: type)
        let voteData = VoteNotification(threadID: threadID, participantName: user, vote: vote, type: typeStr)
        if let encoded = try? JSONEncoder().encode(voteData) {
            sendSecureData(payload: encoded, type: "vote")
        }
    }
    
    func sendTypingState(to threadID: UUID, isTyping: Bool, user: String) {
        let status = TypingStatusNotification(threadID: threadID, participantName: user, isTyping: isTyping)
        if let encoded = try? JSONEncoder().encode(status) {
            sendSecureData(payload: encoded, type: "typing")
        }
    }

    func sendThreadJoin(to threadID: UUID, participantName: String, isJoining: Bool) {
        let joinNotif = ThreadJoinNotification(threadID: threadID, participantName: participantName, isJoining: isJoining)
        if let encoded = try? JSONEncoder().encode(joinNotif) {
            sendSecureData(payload: encoded, type: "thread_join")
            print("📤 参加通知送信: \(participantName) \(isJoining ? "参加" : "離脱")")
        }
    }

    func sendAdBoost<T: Encodable>(_ boost: T, adId: String = "") {
        if let encoded = try? JSONEncoder().encode(boost) { sendSecureData(payload: encoded, type: "ad_boost") }
    }
    func sendAdvertisement<T: Encodable>(_ adData: T) {
        if let encoded = try? JSONEncoder().encode(adData) { sendSecureData(payload: encoded, type: "advertisement") }
    }
    /// フレンドにのみ広告を送信
    func sendAdvertisementToFriends<T: Encodable>(_ adData: T) {
        guard let encoded = try? JSONEncoder().encode(adData) else {
            addLog("❌ 広告エンコードエラー")
            return
        }
        let packet = P2PPacket(type: "advertisement", payload: encoded)
        guard let dataToSend = try? JSONEncoder().encode(packet) else {
            addLog("❌ パケットエンコードエラー")
            return
        }

        let friendDeviceNames = Set(FriendManager.shared.friends.map { $0.deviceName })
        let friendPeers = session.connectedPeers.filter { friendDeviceNames.contains($0.displayName) }

        guard !friendPeers.isEmpty else {
            addLog("⚠️ 接続中のフレンドがいません")
            return
        }

        do {
            try session.send(dataToSend, toPeers: friendPeers, with: .reliable)
            addLog("✅ フレンドに広告を送信（\(friendPeers.count)人）")
        } catch {
            addLog("❌ 広告送信エラー: \(error.localizedDescription)")
        }
    }
    func sendFriendRequest(to target: String) {
        let reqData = ["target": target, "action": "request"]
        if let encoded = try? JSONEncoder().encode(reqData) { sendSecureData(payload: encoded, type: "friend_request") }
    }
    func sendFriendRequest(to peer: MCPeerID) { sendFriendRequest(to: peer.displayName) }
    func sendFriendRequestData(_ data: Data, to target: Any? = nil) { sendSecureData(payload: data, type: "friend_request_data") }
    func sendProximityCallData(_ data: Data, to target: Any? = nil) { sendSecureData(payload: data, type: "proximity_call") }
    func sendProfile<T: Encodable>(_ profile: T) {
        if let encoded = try? JSONEncoder().encode(profile) { sendSecureData(payload: encoded, type: "profile_update") }
    }

    // MARK: - Direct Chat Methods

    func sendDirectMessage(_ message: DirectMessage, to targetDeviceName: String) {
        guard let targetPeer = session.connectedPeers.first(where: { $0.displayName == targetDeviceName }) else {
            addLog("⚠️ 送信先が見つかりません: \(targetDeviceName)")
            return
        }

        guard let encoded = try? JSONEncoder().encode(message) else {
            addLog("❌ ダイレクトメッセージのエンコードエラー")
            return
        }

        do {
            let packet = P2PPacket(type: "direct_message", payload: encoded)
            let packetData = try JSONEncoder().encode(packet)
            try session.send(packetData, toPeers: [targetPeer], with: .reliable)
            addLog("📤 ダイレクトメッセージ送信: \(targetDeviceName)")
        } catch {
            addLog("❌ ダイレクトメッセージ送信エラー: \(error.localizedDescription)")
        }
    }

    // MARK: - Media Message Methods

    /// Send a media message (image or video) with thumbnail via BLE
    func sendMediaMessage(
        threadID: UUID,
        senderName: String,
        mediaType: MediaType,
        mediaID: UUID,
        thumbnailData: Data?,
        originalSize: Int,
        width: Int,
        height: Int,
        duration: TimeInterval? = nil,
        caption: String = ""
    ) {
        let mediaMessage = Message(
            id: UUID(),
            content: caption.isEmpty ? "[MEDIA]" : caption,
            timestamp: Date(),
            senderID: senderName,
            threadID: threadID,
            signature: nil,
            publicKey: nil,
            isVerified: false,
            priority: .normal,
            expiresAt: nil,
            mediaType: mediaType,
            mediaID: mediaID,
            thumbnailData: thumbnailData,
            originalMediaSize: originalSize,
            mediaDuration: duration,
            mediaWidth: width,
            mediaHeight: height
        )

        // Send via existing message system (thumbnail included in message)
        sendMessage(mediaMessage)
        addLog("📤 メディアメッセージ送信: \(mediaType.rawValue)")
    }

    /// Send large media file via Wi-Fi using sendResource
    func sendResourceMedia(_ url: URL, mediaID: UUID, mediaType: MediaType, to peers: [MCPeerID]? = nil) {
        let targetPeers = peers ?? session.connectedPeers
        guard !targetPeers.isEmpty else {
            addLog("⚠️ 接続ピアがありません（リソース送信）")
            return
        }

        let resourceName = "\(mediaID.uuidString)_\(mediaType.rawValue).\(url.pathExtension)"

        for peer in targetPeers {
            session.sendResource(at: url, withName: resourceName, toPeer: peer) { [weak self] error in
                Task { @MainActor in
                    if let error = error {
                        self?.addLog("❌ リソース送信エラー to \(peer.displayName): \(error.localizedDescription)")
                    } else {
                        self?.addLog("✅ リソース送信完了 to \(peer.displayName): \(resourceName)")
                    }
                }
            }
        }

        addLog("📤 リソース送信開始: \(resourceName) to \(targetPeers.count) peers")
    }

    /// Request original media from peer
    func requestMedia(_ mediaID: UUID, from peerName: String) {
        let request = MediaRequest(
            mediaID: mediaID,
            requesterPeerID: myPeerID.displayName,
            requestType: .original
        )
        if let encoded = try? JSONEncoder().encode(request) {
            sendSecureData(payload: encoded, type: "media_request")
            addLog("📨 メディアリクエスト送信: \(mediaID)")
        }
    }

    // MARK: - メディアリクエストハンドラ

    nonisolated private func handleMediaRequest(_ request: MediaRequest, from peerID: MCPeerID) {
        Task { @MainActor in
            addLog("📥 メディアリクエスト処理: \(request.mediaID)")

            // ローカルにメディアがあるか確認
            if let url = StorageManager.shared.getMediaFileURL(request.mediaID) {
                // 元ファイルを送信
                sendResourceMedia(url, mediaID: request.mediaID, mediaType: .image, to: [peerID])
                addLog("📤 メディア送信開始: \(request.mediaID) -> \(peerID.displayName)")
            } else if let url = MediaManager.shared.getCachedFileURL(request.mediaID) {
                // キャッシュから送信
                sendResourceMedia(url, mediaID: request.mediaID, mediaType: .image, to: [peerID])
                addLog("📤 キャッシュからメディア送信: \(request.mediaID) -> \(peerID.displayName)")
            } else {
                addLog("⚠️ リクエストされたメディアが見つかりません: \(request.mediaID)")
            }
        }
    }

    // MARK: - Thread Sync Methods

    /// 接続時にスレッド一覧を相手に送信
    func sendThreadListSync(to peer: MCPeerID) {
        let summaries = threads.map { thread in
            ThreadSummary(
                id: thread.id,
                title: thread.title,
                category: thread.category.rawValue,
                author: thread.participants.first ?? "Unknown",
                createdAt: thread.createdAt,
                lastUpdate: thread.lastUpdate,
                messageCount: thread.messages.count,
                participants: thread.participants
            )
        }
        let syncData = ThreadSyncData(threads: summaries)
        if let encoded = try? JSONEncoder().encode(syncData) {
            // 特定のピアにのみ送信
            do {
                let packet = P2PPacket(type: "thread_sync", payload: encoded)
                let encData = try JSONEncoder().encode(packet)
                try session.send(encData, toPeers: [peer], with: .reliable)
                addLog("📤 スレッド同期送信: \(summaries.count)件 -> \(peer.displayName)")
            } catch {
                addLog("⚠️ スレッド同期送信エラー: \(error.localizedDescription)")
            }
        }
    }

    /// 受信したスレッド一覧を処理し、持っていないスレッドをリクエスト
    private func handleThreadSync(_ syncData: ThreadSyncData, from peerID: MCPeerID) {
        for summary in syncData.threads {
            // 自分が持っていないスレッドをリクエスト
            if !threads.contains(where: { $0.id == summary.id }) {
                requestThreadDetail(summary.id, from: peerID)
            } else if let localThread = threads.first(where: { $0.id == summary.id }) {
                // 持っているが、相手の方が新しい場合もリクエスト
                if summary.lastUpdate > localThread.lastUpdate || summary.messageCount > localThread.messages.count {
                    requestThreadDetail(summary.id, from: peerID)
                }
            }
        }
    }

    /// スレッド詳細をリクエスト
    private func requestThreadDetail(_ threadID: UUID, from peer: MCPeerID) {
        if let encoded = try? JSONEncoder().encode(threadID) {
            do {
                let packet = P2PPacket(type: "thread_request", payload: encoded)
                let encData = try JSONEncoder().encode(packet)
                try session.send(encData, toPeers: [peer], with: .reliable)
                addLog("📥 スレッド詳細リクエスト: \(threadID)")
            } catch {
                addLog("⚠️ スレッドリクエストエラー: \(error.localizedDescription)")
            }
        }
    }

    /// スレッド詳細を送信
    private func sendThreadDetail(_ threadID: UUID, to peer: MCPeerID) {
        guard let thread = threads.first(where: { $0.id == threadID }) else {
            addLog("⚠️ リクエストされたスレッドが見つかりません: \(threadID)")
            return
        }
        if let encoded = try? JSONEncoder().encode(thread) {
            do {
                let packet = P2PPacket(type: "thread_detail", payload: encoded)
                let encData = try JSONEncoder().encode(packet)
                try session.send(encData, toPeers: [peer], with: .reliable)
                addLog("📤 スレッド詳細送信: \(thread.title)")
            } catch {
                addLog("⚠️ スレッド詳細送信エラー: \(error.localizedDescription)")
            }
        }
    }

    /// 受信したスレッドをマージ
    private func mergeThread(_ receivedThread: Thread) {
        if let index = threads.firstIndex(where: { $0.id == receivedThread.id }) {
            // 既存スレッドにメッセージをマージ
            var updated = threads[index]
            for msg in receivedThread.messages {
                if !updated.messages.contains(where: { $0.id == msg.id }) {
                    updated.messages.append(msg)
                }
            }
            // 参加者をマージ
            for p in receivedThread.participants {
                updated.addParticipant(p)
            }
            // lastUpdateを更新
            if receivedThread.lastUpdate > updated.lastUpdate {
                updated.lastUpdate = receivedThread.lastUpdate
            }
            updated.messages.sort { $0.timestamp < $1.timestamp }
            threads[index] = updated
            // 受信スレッドは自動保存しない（ユーザーが明示的に保存するまで）
            addLog("🔄 スレッドマージ完了: \(updated.title)")
        } else {
            // 新規スレッドとして追加
            threads.insert(receivedThread, at: 0)
            // 受信スレッドは自動保存しない（ユーザーが明示的に保存するまで）
            addLog("➕ 新規スレッド追加: \(receivedThread.title)")
        }
    }

    /// 手動でスレッド同期を実行（全ピアに対して）
    func syncThreadsWithAllPeers() {
        for peer in session.connectedPeers {
            sendThreadListSync(to: peer)
        }
        addLog("🔄 全ピアとスレッド同期開始")
    }
}

