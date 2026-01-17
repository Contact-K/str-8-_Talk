import Foundation
import SwiftData
import Combine
import UIKit
import CryptoKit

// MARK: - Friend Models

@Model
class StoredFriend {
    @Attribute(.unique) var id: UUID
    var deviceName: String
    var publicKeyData: Data
    var trustScore: Int
    var addedDate: Date
    var lastSeenDate: Date
    var notes: String
    var isFavorite: Bool
    
    // 統計
    var totalInteractions: Int
    var verifiedMessages: Int
    var unverifiedMessages: Int
    
    init(
        id: UUID = UUID(),
        deviceName: String,
        publicKeyData: Data,
        trustScore: Int = 50,
        addedDate: Date = Date(),
        lastSeenDate: Date = Date(),
        notes: String = "",
        isFavorite: Bool = false
    ) {
        self.id = id
        self.deviceName = deviceName
        self.publicKeyData = publicKeyData
        self.trustScore = trustScore
        self.addedDate = addedDate
        self.lastSeenDate = lastSeenDate
        self.notes = notes
        self.isFavorite = isFavorite
        self.totalInteractions = 0
        self.verifiedMessages = 0
        self.unverifiedMessages = 0
    }
    
    func toFriend() -> Friend {
        Friend(
            id: id,
            deviceName: deviceName,
            publicKeyData: publicKeyData,
            trustScore: trustScore,
            addedDate: addedDate,
            lastSeenDate: lastSeenDate,
            notes: notes,
            isFavorite: isFavorite,
            totalInteractions: totalInteractions,
            verifiedMessages: verifiedMessages,
            unverifiedMessages: unverifiedMessages
        )
    }
}

struct Friend: Identifiable, Codable {
    let id: UUID
    var deviceName: String
    var publicKeyData: Data
    var trustScore: Int // 0-100
    var addedDate: Date
    var lastSeenDate: Date
    var notes: String
    var isFavorite: Bool
    var isNearby: Bool = false
    
    // 統計
    var totalInteractions: Int
    var verifiedMessages: Int
    var unverifiedMessages: Int
    
    var trustLevel: TrustLevel {
        switch trustScore {
        case 80...100: return .high
        case 50...79: return .medium
        case 20...49: return .low
        default: return .untrusted
        }
    }
    
    var publicKeyString: String {
        publicKeyData.base64EncodedString()
    }
    
    mutating func incrementInteraction(verified: Bool) {
        totalInteractions += 1
        if verified {
            verifiedMessages += 1
            // 検証済みメッセージで信頼スコアを上げる
            trustScore = min(100, trustScore + 1)
        } else {
            unverifiedMessages += 1
            // 未検証メッセージで信頼スコアを下げる
            trustScore = max(0, trustScore - 2)
        }
    }
}

enum TrustLevel: String {
    case high = "高"
    case medium = "中"
    case low = "低"
    case untrusted = "未確認"
    
    var color: String {
        switch self {
        case .high: return "green"
        case .medium: return "blue"
        case .low: return "orange"
        case .untrusted: return "red"
        }
    }
    
    var icon: String {
        switch self {
        case .high: return "checkmark.shield.fill"
        case .medium: return "shield.fill"
        case .low: return "exclamationmark.shield.fill"
        case .untrusted: return "xmark.shield.fill"
        }
    }
}

// MARK: - Friend Request

struct FriendRequest: Codable, Identifiable {
    let id: UUID
    let senderDeviceName: String
    let senderPublicKey: Data
    let recipientDeviceName: String  // 受取人のデバイス名
    let message: String
    let timestamp: Date
    // プロフィール情報（表示用）
    var senderDisplayName: String?
    var senderIconEmoji: String?

    init(senderDeviceName: String, recipientDeviceName: String, senderPublicKey: Data, message: String = "", displayName: String? = nil, iconEmoji: String? = nil) {
        self.id = UUID()
        self.senderDeviceName = senderDeviceName
        self.recipientDeviceName = recipientDeviceName
        self.senderPublicKey = senderPublicKey
        self.message = message
        self.timestamp = Date()
        self.senderDisplayName = displayName
        self.senderIconEmoji = iconEmoji
    }
}

// MARK: - Friend Request Response

struct FriendRequestResponse: Codable, Identifiable {
    let id: UUID
    let requestID: UUID
    let responderDeviceName: String
    let responderPublicKey: Data
    let accepted: Bool
    let timestamp: Date

    init(requestID: UUID, responderDeviceName: String, responderPublicKey: Data, accepted: Bool) {
        self.id = UUID()
        self.requestID = requestID
        self.responderDeviceName = responderDeviceName
        self.responderPublicKey = responderPublicKey
        self.accepted = accepted
        self.timestamp = Date()
    }
}

// MARK: - Proximity Call

struct ProximityCall: Codable, Identifiable {
    let id: UUID
    let callerDeviceName: String
    let callerPublicKey: Data
    let message: String
    let timestamp: Date
    let callType: CallType
    
    enum CallType: String, Codable {
        case voice = "音声"
        case text = "テキスト"
        case silent = "静音"
    }
    
    init(callerDeviceName: String, callerPublicKey: Data, message: String = "", callType: CallType = .silent) {
        self.id = UUID()
        self.callerDeviceName = callerDeviceName
        self.callerPublicKey = callerPublicKey
        self.message = message
        self.timestamp = Date()
        self.callType = callType
    }
}

// MARK: - Proximity Call Response

struct ProximityCallResponse: Codable, Identifiable, Equatable {
    let id: UUID
    let callID: UUID
    let responderDeviceName: String
    let accepted: Bool
    let message: String
    let timestamp: Date

    init(callID: UUID, responderDeviceName: String, accepted: Bool, message: String = "") {
        self.id = UUID()
        self.callID = callID
        self.responderDeviceName = responderDeviceName
        self.accepted = accepted
        self.message = message
        self.timestamp = Date()
    }
}

// MARK: - Friend Manager

@MainActor
class FriendManager: ObservableObject {
    static let shared = FriendManager()
    
    @Published var friends: [Friend] = []
    @Published var pendingRequests: [FriendRequest] = []
    @Published var incomingCalls: [ProximityCall] = []
    @Published var blockedDevices: Set<String> = [] // ブロック済みデバイス名
    
    private var modelContainer: ModelContainer?
    private var modelContext: ModelContext?
    
    private init() {
        setupContainer()
        loadFriends()
        loadBlockedDevices()
    }
    
    private func setupContainer() {
        let schema = Schema([StoredFriend.self])
        let configuration = ModelConfiguration("FriendStore", schema: schema, isStoredInMemoryOnly: false)

        do {
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
            if let container = modelContainer {
                modelContext = ModelContext(container)
                print("✅ フレンド管理ストレージを初期化")
            }
        } catch {
            print("❌ フレンド管理の初期化エラー: \(error)")
            // フォールバック: インメモリで動作
            do {
                let fallbackConfig = ModelConfiguration("FriendStore", schema: schema, isStoredInMemoryOnly: true)
                modelContainer = try ModelContainer(for: schema, configurations: [fallbackConfig])
                if let container = modelContainer {
                    modelContext = ModelContext(container)
                    print("⚠️ フレンド管理: インメモリモードで初期化")
                }
            } catch {
                print("❌ フレンド管理: インメモリ初期化も失敗: \(error)")
            }
        }
    }
    
    // MARK: - Friend Operations
    
    func loadFriends() {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredFriend>(
                sortBy: [SortDescriptor(\.lastSeenDate, order: .reverse)]
            )
            let storedFriends = try context.fetch(descriptor)
            friends = storedFriends.map { $0.toFriend() }
            print("✅ \(friends.count)人のフレンドを読み込み")
        } catch {
            print("❌ フレンド読み込みエラー: \(error)")
        }
    }
    
    func addFriend(_ friend: Friend) {
        guard let context = modelContext else { return }
        
        // 既に存在するかチェック
        if friends.contains(where: { $0.deviceName == friend.deviceName }) {
            print("⚠️ フレンドは既に追加済み")
            return
        }
        
        let storedFriend = StoredFriend(
            id: friend.id,
            deviceName: friend.deviceName,
            publicKeyData: friend.publicKeyData,
            trustScore: friend.trustScore,
            notes: friend.notes,
            isFavorite: friend.isFavorite
        )
        
        context.insert(storedFriend)
        
        do {
            try context.save()
            friends.append(friend)
            print("✅ フレンドを追加: \(friend.deviceName)")

            // フレンド追加時にスターを獲得
            ShopManager.shared.earnStars(amount: 5, reason: .friendAdded)
        } catch {
            print("❌ フレンド追加エラー: \(error)")
        }
    }
    
    func removeFriend(_ friendID: UUID) {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredFriend>(
                predicate: #Predicate { $0.id == friendID }
            )
            let storedFriends = try context.fetch(descriptor)
            
            if let friend = storedFriends.first {
                context.delete(friend)
                try context.save()
                friends.removeAll { $0.id == friendID }
                print("🗑️ フレンドを削除")
            }
        } catch {
            print("❌ フレンド削除エラー: \(error)")
        }
    }
    
    func updateFriend(_ friend: Friend) {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredFriend>(
                predicate: #Predicate { $0.id == friend.id }
            )
            let storedFriends = try context.fetch(descriptor)
            
            if let storedFriend = storedFriends.first {
                storedFriend.deviceName = friend.deviceName
                storedFriend.trustScore = friend.trustScore
                storedFriend.lastSeenDate = friend.lastSeenDate
                storedFriend.notes = friend.notes
                storedFriend.isFavorite = friend.isFavorite
                storedFriend.totalInteractions = friend.totalInteractions
                storedFriend.verifiedMessages = friend.verifiedMessages
                storedFriend.unverifiedMessages = friend.unverifiedMessages
                
                try context.save()
                
                if let index = friends.firstIndex(where: { $0.id == friend.id }) {
                    friends[index] = friend
                }
                
                print("✅ フレンド情報を更新")
            }
        } catch {
            print("❌ フレンド更新エラー: \(error)")
        }
    }
    
    func updateLastSeen(deviceName: String) {
        if let index = friends.firstIndex(where: { $0.deviceName == deviceName }) {
            friends[index].lastSeenDate = Date()
            updateFriend(friends[index])
        }
    }
    
    func updateNearbyStatus(nearbyDevices: [String]) {
        for index in friends.indices {
            friends[index].isNearby = nearbyDevices.contains(friends[index].deviceName)
        }
    }

    func toggleFavorite(_ friendID: UUID) {
        guard let index = friends.firstIndex(where: { $0.id == friendID }) else { return }

        // 明示的にUI更新をトリガー
        objectWillChange.send()

        friends[index].isFavorite.toggle()
        updateFriend(friends[index])
        print("⭐️ お気に入り切り替え: \(friends[index].deviceName) → \(friends[index].isFavorite)")
    }
    
    // MARK: - Friend Requests
    
    func sendFriendRequest(to deviceName: String, publicKey: Data, message: String = "", via multipeerManager: MultipeerManager? = nil) {
        // 自分自身には送信できない
        guard deviceName != UIDevice.current.name else {
            print("⚠️ 自分自身にフレンドリクエストは送信できません")
            return
        }

        // 自分のプロフィール情報を取得
        let myProfile = UserProfileManager.shared.myProfile
        let request = FriendRequest(
            senderDeviceName: UIDevice.current.name,
            recipientDeviceName: deviceName,
            senderPublicKey: CryptoManager.shared.publicKey.rawRepresentation,
            message: message,
            displayName: myProfile?.displayName,
            iconEmoji: myProfile?.iconEmoji
        )

        // P2Pで送信
        if let manager = multipeerManager {
            if let data = try? JSONEncoder().encode(request) {
                manager.sendFriendRequestData(data, to: deviceName)
            }
        }

        print("📤 フレンドリクエスト送信: \(deviceName)")
    }
    
    func receiveFriendRequest(_ request: FriendRequest) {
        // 宛先チェック（自分宛てでなければスキップ）
        guard request.recipientDeviceName == UIDevice.current.name else {
            print("⏭️ 自分宛てではないリクエストをスキップ: \(request.recipientDeviceName)")
            return
        }

        // ブロック済みデバイスからのリクエストは拒否
        guard !isBlocked(request.senderDeviceName) else {
            print("🚫 ブロック済みデバイスからのリクエストを拒否: \(request.senderDeviceName)")
            return
        }

        // 既にフレンドの場合は拒否
        guard !friends.contains(where: { $0.deviceName == request.senderDeviceName }) else {
            print("⚠️ 既にフレンドです: \(request.senderDeviceName)")
            return
        }

        // 重複チェック
        guard !pendingRequests.contains(where: { $0.senderDeviceName == request.senderDeviceName }) else {
            print("⚠️ 既にリクエスト済み: \(request.senderDeviceName)")
            return
        }

        pendingRequests.append(request)
        print("📥 フレンドリクエスト受信: \(request.senderDeviceName) -> \(request.recipientDeviceName)")
    }
    
    func acceptFriendRequest(_ request: FriendRequest, via multipeerManager: MultipeerManager? = nil) {
        let newFriend = Friend(
            id: UUID(),
            deviceName: request.senderDeviceName,
            publicKeyData: request.senderPublicKey,
            trustScore: 60, // リクエスト承認で初期信頼度は60
            addedDate: Date(),
            lastSeenDate: Date(),
            notes: "",
            isFavorite: false,
            totalInteractions: 0,
            verifiedMessages: 0,
            unverifiedMessages: 0
        )

        addFriend(newFriend)
        pendingRequests.removeAll { $0.id == request.id }

        // 承認通知を送信者に送る
        if let manager = multipeerManager {
            let response = FriendRequestResponse(
                requestID: request.id,
                responderDeviceName: UIDevice.current.name,
                responderPublicKey: CryptoManager.shared.publicKey.rawRepresentation,
                accepted: true
            )
            if let data = try? JSONEncoder().encode(response) {
                manager.sendFriendRequestData(data, to: request.senderDeviceName)
            }
        }

        // 即座にUI更新をトリガー
        objectWillChange.send()

        print("✅ フレンドリクエストを承認: \(request.senderDeviceName)")
    }

    func receiveFriendRequestResponse(_ response: FriendRequestResponse) {
        if response.accepted {
            // 相手が承認したので、こちらもフレンドに追加
            let newFriend = Friend(
                id: UUID(),
                deviceName: response.responderDeviceName,
                publicKeyData: response.responderPublicKey,
                trustScore: 60,
                addedDate: Date(),
                lastSeenDate: Date(),
                notes: "",
                isFavorite: false,
                totalInteractions: 0,
                verifiedMessages: 0,
                unverifiedMessages: 0
            )
            addFriend(newFriend)
            objectWillChange.send()
            print("✅ フレンドリクエストが承認されました: \(response.responderDeviceName)")
        } else {
            print("❌ フレンドリクエストが拒否されました: \(response.responderDeviceName)")
        }
    }
    
    func rejectFriendRequest(_ request: FriendRequest) {
        pendingRequests.removeAll { $0.id == request.id }
        print("❌ フレンドリクエストを拒否")
    }
    
    // MARK: - Proximity Calls
    
    func sendProximityCall(to friendID: UUID, message: String = "", type: ProximityCall.CallType = .silent, via multipeerManager: MultipeerManager? = nil) {
        guard let friend = friends.first(where: { $0.id == friendID }) else { return }
        
        Task { @MainActor in
            let call = ProximityCall(
                callerDeviceName: UIDevice.current.name,
                callerPublicKey: CryptoManager.shared.publicKey.rawRepresentation,
                message: message,
                callType: type
            )
            
            // P2Pで送信
            if let manager = multipeerManager {
                if let data = try? JSONEncoder().encode(call) {
                    manager.sendProximityCallData(data, to: friend.deviceName)
                }
            }
            
            print("📞 近接呼び出し送信: \(friend.deviceName) (\(type.rawValue))")
        }
    }
    
    func receiveProximityCall(_ call: ProximityCall) {
        // フレンド登録済みユーザーからの呼び出しのみ許可
        guard friends.contains(where: { $0.deviceName == call.callerDeviceName }) else {
            print("⚠️ フレンド未登録ユーザーからの呼び出しを拒否: \(call.callerDeviceName)")
            return
        }

        incomingCalls.append(call)

        // ハプティクスフィードバック（複数回で目立たせる）
        Task { @MainActor in
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.warning)
            try? await Task.sleep(nanoseconds: 300_000_000)
            generator.notificationOccurred(.warning)
        }

        print("📲 近接呼び出し受信: \(call.callerDeviceName)")
    }
    
    func answerCall(_ call: ProximityCall, via multipeerManager: MultipeerManager? = nil) {
        incomingCalls.removeAll { $0.id == call.id }

        // 応答を送信者に送る
        if let manager = multipeerManager {
            let response = ProximityCallResponse(
                callID: call.id,
                responderDeviceName: UIDevice.current.name,
                accepted: true,
                message: "応答しました"
            )
            if let data = try? JSONEncoder().encode(response) {
                manager.sendProximityCallData(data, to: call.callerDeviceName)
            }
        }

        print("✅ 呼び出しに応答")
    }

    func dismissCall(_ call: ProximityCall, via multipeerManager: MultipeerManager? = nil) {
        incomingCalls.removeAll { $0.id == call.id }

        // 拒否通知を送信
        if let manager = multipeerManager {
            let response = ProximityCallResponse(
                callID: call.id,
                responderDeviceName: UIDevice.current.name,
                accepted: false,
                message: "応答できません"
            )
            if let data = try? JSONEncoder().encode(response) {
                manager.sendProximityCallData(data, to: call.callerDeviceName)
            }
        }

        print("❌ 呼び出しを拒否")
    }

    func receiveProximityCallResponse(_ response: ProximityCallResponse) {
        if response.accepted {
            print("✅ 近接呼び出しが応答されました: \(response.responderDeviceName)")
            // チャット開始のための通知を送信
            acceptedCallResponse = response
        } else {
            print("❌ 近接呼び出しが拒否されました: \(response.responderDeviceName)")
        }
    }

    // 呼び出し応答を受け取った時に設定される（UIで監視してチャットを開始）
    @Published var acceptedCallResponse: ProximityCallResponse?
    
    // MARK: - Trust Score
    
    func adjustTrustScore(for deviceName: String, verified: Bool) {
        if let index = friends.firstIndex(where: { $0.deviceName == deviceName }) {
            friends[index].incrementInteraction(verified: verified)
            updateFriend(friends[index])
        }
    }
    
    func getFriend(byDeviceName name: String) -> Friend? {
        friends.first(where: { $0.deviceName == name })
    }
    
    func getFriend(byPublicKey publicKey: Data) -> Friend? {
        friends.first(where: { $0.publicKeyData == publicKey })
    }
    
    // MARK: - Statistics
    
    var totalFriends: Int {
        friends.count
    }
    
    var nearbyFriends: Int {
        friends.filter { $0.isNearby }.count
    }
    
    var trustedFriends: Int {
        friends.filter { $0.trustLevel == .high }.count
    }
    
    // MARK: - ブロック機能
    
    func blockFriend(_ deviceName: String) {
        blockedDevices.insert(deviceName)
        saveBlockedDevices()
        
        // フレンドリストから削除
        if let friend = friends.first(where: { $0.deviceName == deviceName }) {
            removeFriend(friend.id)
        }
        
        print("🚫 フレンドをブロック: \(deviceName)")
    }
    
    func unblockFriend(_ deviceName: String) {
        blockedDevices.remove(deviceName)
        saveBlockedDevices()
        print("✅ ブロックを解除: \(deviceName)")
    }
    
    func isBlocked(_ deviceName: String) -> Bool {
        blockedDevices.contains(deviceName)
    }
    
    private func loadBlockedDevices() {
        if let saved = UserDefaults.standard.array(forKey: "blockedDevices") as? [String] {
            blockedDevices = Set(saved)
        }
    }
    
    private func saveBlockedDevices() {
        UserDefaults.standard.set(Array(blockedDevices), forKey: "blockedDevices")
    }
    
    // MARK: - 検索・フィルタリング
    
    func searchFriends(query: String) -> [Friend] {
        guard !query.isEmpty else { return friends }
        let lowerQuery = query.lowercased()
        return friends.filter { friend in
            friend.deviceName.lowercased().contains(lowerQuery) ||
            friend.notes.lowercased().contains(lowerQuery)
        }
    }
    
    func filterFriends(by trustLevel: TrustLevel?) -> [Friend] {
        guard let level = trustLevel else { return friends }
        return friends.filter { $0.trustLevel == level }
    }
    
    func filterFriends(by status: FriendStatus) -> [Friend] {
        switch status {
        case .all:
            return friends
        case .nearby:
            return friends.filter { $0.isNearby }
        case .favorites:
            return friends.filter { $0.isFavorite }
        case .trusted:
            return friends.filter { $0.trustLevel == .high }
        }
    }
    
    // MARK: - フレンド共有機能
    
    func shareFriend(_ friend: Friend) -> String {
        // フレンド情報を共有可能な形式でエクスポート
        let shareData: [String: Any] = [
            "deviceName": friend.deviceName,
            "publicKey": friend.publicKeyString,
            "trustScore": friend.trustScore,
            "addedDate": friend.addedDate.timeIntervalSince1970
        ]
        
        if let jsonData = try? JSONSerialization.data(withJSONObject: shareData),
           let jsonString = String(data: jsonData, encoding: .utf8) {
            return jsonString
        }
        
        return ""
    }
    
    func importFriend(from jsonString: String) -> Friend? {
        guard let data = jsonString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let deviceName = json["deviceName"] as? String,
              let publicKeyString = json["publicKey"] as? String,
              let publicKeyData = Data(base64Encoded: publicKeyString),
              let trustScore = json["trustScore"] as? Int else {
            return nil
        }
        
        return Friend(
            id: UUID(),
            deviceName: deviceName,
            publicKeyData: publicKeyData,
            trustScore: trustScore,
            addedDate: Date(),
            lastSeenDate: Date(),
            notes: "",
            isFavorite: false,
            totalInteractions: 0,
            verifiedMessages: 0,
            unverifiedMessages: 0
        )
    }
    
    func isFriend(_ deviceName: String) -> Bool {
        return friends.contains(where: { $0.deviceName == deviceName })
    }
}

enum FriendStatus: String, CaseIterable {
    case all = "すべて"
    case nearby = "近くにいる"
    case favorites = "お気に入り"
    case trusted = "信頼できる"
    
    var icon: String {
        switch self {
        case .all: return "person.2.fill"
        case .nearby: return "location.fill"
        case .favorites: return "star.fill"
        case .trusted: return "checkmark.shield.fill"
        }
    }
}
