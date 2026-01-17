import Foundation
import SwiftData
import UIKit
import Combine

// MARK: - User Profile Models

@Model
class StoredUserProfile {
    @Attribute(.unique) var deviceName: String
    var displayName: String
    var iconEmoji: String
    var createdAt: Date
    var updatedAt: Date
    
    init(deviceName: String, displayName: String, iconEmoji: String) {
        self.deviceName = deviceName
        self.displayName = displayName
        self.iconEmoji = iconEmoji
        self.createdAt = Date()
        self.updatedAt = Date()
    }
    
    func toUserProfile() -> UserProfile {
        UserProfile(
            deviceName: deviceName,
            displayName: displayName,
            iconEmoji: iconEmoji,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

struct UserProfile: Codable, Identifiable, Equatable {
    let id: String // deviceName
    var deviceName: String
    var displayName: String
    var iconEmoji: String
    var createdAt: Date
    var updatedAt: Date
    // 匿名プロフィール（スレッド用）- 受信した場合に保存
    var anonymousDisplayName: String?
    var anonymousIconEmoji: String?

    init(deviceName: String, displayName: String, iconEmoji: String, createdAt: Date = Date(), updatedAt: Date = Date(), anonymousDisplayName: String? = nil, anonymousIconEmoji: String? = nil) {
        self.id = deviceName
        self.deviceName = deviceName
        self.displayName = displayName
        self.iconEmoji = iconEmoji
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.anonymousDisplayName = anonymousDisplayName
        self.anonymousIconEmoji = anonymousIconEmoji
    }
}

// MARK: - User Profile Manager

@MainActor
class UserProfileManager: ObservableObject {
    static let shared = UserProfileManager()

    @Published var myProfile: UserProfile?
    @Published var profiles: [String: UserProfile] = [:] // deviceName -> Profile

    // メッセージから取得した匿名名の一時キャッシュ (deviceName -> anonymousName)
    private var anonymousNameCache: [String: String] = [:]
    private var anonymousEmojiCache: [String: String] = [:]

    private var modelContainer: ModelContainer?
    private var modelContext: ModelContext?
    
    // 利用可能な絵文字リスト
    let availableEmojis = ["😀", "😃", "😄", "😁", "😆", "😅", "🤣", "😂", "🙂", "🙃", "😉", "😊", "😇", "🥰", "😍", "🤩", "😘", "😗", "😚", "😙", "😋", "😛", "😜", "🤪", "😝", "🤑", "🤗", "🤭", "🤫", "🤔", "🤐", "🤨", "😐", "😑", "😶", "😏", "😒", "🙄", "😬", "🤥", "😌", "😔", "😪", "🤤", "😴", "😷", "🤒", "🤕", "🤢", "🤮", "🤧", "🥵", "🥶", "😶‍🌫️", "😵", "😵‍💫", "🤯", "🤠", "🥳", "😎", "🤓", "🧐", "😕", "😟", "🙁", "☹️", "😮", "😯", "😲", "😳", "🥺", "😦", "😧", "😨", "😰", "😥", "😢", "😭", "😱", "😖", "😣", "😞", "😓", "😩", "😫", "🥱", "😤", "😡", "😠", "🤬", "😈", "👿", "💀", "☠️", "💩", "🤡", "👹", "👺", "👻", "👽", "👾", "🤖", "😺", "😸", "😹", "😻", "😼", "😽", "🙀", "😿", "😾"]
    
    private init() {
        setupContainer()
        loadMyProfile()
        loadProfiles()
    }
    
    private func setupContainer() {
        let schema = Schema([StoredUserProfile.self])
        let configuration = ModelConfiguration("UserProfileStore", schema: schema, isStoredInMemoryOnly: false)
        
        do {
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
            modelContext = ModelContext(modelContainer!)
            print("✅ ユーザープロフィールストレージを初期化")
        } catch {
            print("❌ ユーザープロフィールストレージの初期化エラー: \(error)")
        }
    }
    
    // MARK: - Profile Operations
    
    func loadMyProfile() {
        let deviceName = UIDevice.current.name
        
        guard let context = modelContext else {
            // コンテキストがない場合はデフォルトプロフィールを作成
            createDefaultProfile(for: deviceName)
            return
        }
        
        do {
            let descriptor = FetchDescriptor<StoredUserProfile>(
                predicate: #Predicate { $0.deviceName == deviceName }
            )
            let stored = try context.fetch(descriptor)
            
            if let storedProfile = stored.first {
                myProfile = storedProfile.toUserProfile()
            } else {
                createDefaultProfile(for: deviceName)
            }
        } catch {
            print("❌ プロフィール読み込みエラー: \(error)")
            createDefaultProfile(for: deviceName)
        }
    }
    
    func loadProfiles() {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredUserProfile>()
            let stored = try context.fetch(descriptor)
            
            profiles = Dictionary(uniqueKeysWithValues: stored.map { ($0.deviceName, $0.toUserProfile()) })
        } catch {
            print("❌ プロフィール一覧読み込みエラー: \(error)")
        }
    }
    
    private func createDefaultProfile(for deviceName: String) {
        // デバイス名から一貫したランダムなアイコンと名前を生成
        let seed = deviceName.hash
        let emojiIndex = abs(seed) % availableEmojis.count
        let iconEmoji = availableEmojis[emojiIndex]
        
        // ランダムな表示名を生成（動物名など）
        let animalNames = ["ライオン", "ゾウ", "パンダ", "キリン", "ペンギン", "コアラ", "カンガルー", "シマウマ", "キツネ", "ウサギ", "ネコ", "イヌ", "ハムスター", "リス", "クマ", "オオカミ", "シカ", "ウマ", "ブタ", "ニワトリ"]
        let nameIndex = abs(seed / 2) % animalNames.count
        let displayName = "\(animalNames[nameIndex])\(abs(seed) % 1000)"
        
        let profile = UserProfile(
            deviceName: deviceName,
            displayName: displayName,
            iconEmoji: iconEmoji
        )
        
        saveProfile(profile)
        myProfile = profile
    }
    
    func saveProfile(_ profile: UserProfile) {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredUserProfile>(
                predicate: #Predicate { $0.deviceName == profile.deviceName }
            )
            let existing = try context.fetch(descriptor)
            
            if let stored = existing.first {
                stored.displayName = profile.displayName
                stored.iconEmoji = profile.iconEmoji
                stored.updatedAt = Date()
            } else {
                let stored = StoredUserProfile(
                    deviceName: profile.deviceName,
                    displayName: profile.displayName,
                    iconEmoji: profile.iconEmoji
                )
                context.insert(stored)
            }
            
            try context.save()
            
            if profile.deviceName == UIDevice.current.name {
                myProfile = profile
            }
            profiles[profile.deviceName] = profile
            
            print("✅ プロフィールを保存: \(profile.deviceName) - \(profile.displayName)")
        } catch {
            print("❌ プロフィール保存エラー: \(error)")
        }
    }
    
    func updateMyProfile(displayName: String? = nil, iconEmoji: String? = nil, multipeerManager: MultipeerManager? = nil) {
        guard var profile = myProfile else {
            // myProfileがない場合は新規作成
            let deviceName = UIDevice.current.name
            let newProfile = UserProfile(
                deviceName: deviceName,
                displayName: displayName ?? deviceName,
                iconEmoji: iconEmoji ?? "😀"
            )
            saveProfile(newProfile)
            myProfile = newProfile
            return
        }

        if let displayName = displayName {
            profile.displayName = displayName
        }
        if let iconEmoji = iconEmoji {
            profile.iconEmoji = iconEmoji
        }
        profile.updatedAt = Date()

        // 先にメモリ上のmyProfileを更新（UIへの即時反映）
        myProfile = profile

        // データベースに保存
        saveProfile(profile)

        print("✅ マイプロフィール更新: \(profile.displayName) - \(profile.iconEmoji)")

        // P2Pでプロフィールを同期
        if let manager = multipeerManager {
            manager.sendProfile(profile)
        }
    }
    
    func getProfile(for deviceName: String) -> UserProfile? {
        if deviceName == UIDevice.current.name {
            return myProfile
        }
        return profiles[deviceName]
    }
    
    func getDisplayName(for deviceName: String) -> String {
        if let profile = getProfile(for: deviceName) {
            return profile.displayName
        }
        // プロフィールがない場合は匿名名を生成
        return generateAnonymousName(for: deviceName)
    }

    private func generateAnonymousName(for deviceName: String) -> String {
        let seed = abs(deviceName.hashValue)
        let adjectives = ["通りすがりの", "ふらっと", "そこらの", "なんとなく", "偶然の", "気まぐれ", "のんびり", "ひょっこり"]
        let nouns = ["魚", "カニ", "イカ", "タコ", "クラゲ", "エビ", "亀", "イルカ", "クジラ", "サメ", "ヒトデ", "ペンギン"]
        let adj = adjectives[seed % adjectives.count]
        let noun = nouns[(seed / adjectives.count) % nouns.count]
        return adj + noun
    }
    
    func getIconEmoji(for deviceName: String) -> String {
        if let profile = getProfile(for: deviceName) {
            return profile.iconEmoji
        }
        // デフォルトの絵文字（デバイス名から生成）
        let seed = deviceName.hash
        let emojiIndex = abs(seed) % availableEmojis.count
        return availableEmojis[emojiIndex]
    }

    // MARK: - 匿名プロフィール取得（スレッド用）

    /// 匿名スレッド用の表示名を取得
    /// - Parameter deviceName: デバイス名
    /// - Returns: 匿名表示名（設定されている場合）、なければ生成された匿名名
    func getAnonymousDisplayName(for deviceName: String) -> String {
        // まずプロフィールから取得
        if let profile = getProfile(for: deviceName),
           let anonName = profile.anonymousDisplayName, !anonName.isEmpty {
            return anonName
        }
        // メッセージから取得したキャッシュを確認
        if let cachedName = anonymousNameCache[deviceName] {
            return cachedName
        }
        // 匿名名を生成
        return generateAnonymousName(for: deviceName)
    }

    /// 匿名スレッド用のアイコン絵文字を取得
    /// - Parameter deviceName: デバイス名
    /// - Returns: 匿名アイコン絵文字（設定されている場合）、なければ生成された絵文字
    func getAnonymousIconEmoji(for deviceName: String) -> String {
        // まずプロフィールから取得
        if let profile = getProfile(for: deviceName),
           let anonEmoji = profile.anonymousIconEmoji, !anonEmoji.isEmpty {
            return anonEmoji
        }
        // キャッシュを確認
        if let cachedEmoji = anonymousEmojiCache[deviceName] {
            return cachedEmoji
        }
        // デフォルト絵文字を生成
        let seed = deviceName.hash
        let emojiIndex = abs(seed) % availableEmojis.count
        return availableEmojis[emojiIndex]
    }

    /// メッセージから取得した匿名名をキャッシュに保存
    /// - Parameters:
    ///   - deviceName: デバイス名（senderID）
    ///   - anonymousName: メッセージから取得した匿名表示名
    func cacheAnonymousName(for deviceName: String, anonymousName: String) {
        guard deviceName != UIDevice.current.name else { return }
        anonymousNameCache[deviceName] = anonymousName
    }

    /// 匿名絵文字をキャッシュに保存
    func cacheAnonymousEmoji(for deviceName: String, emoji: String) {
        guard deviceName != UIDevice.current.name else { return }
        anonymousEmojiCache[deviceName] = emoji
    }

    /// 自分の匿名プロフィールを更新
    func updateMyAnonymousProfile(displayName: String? = nil, iconEmoji: String? = nil, multipeerManager: MultipeerManager? = nil) {
        guard var profile = myProfile else { return }

        if let displayName = displayName {
            profile.anonymousDisplayName = displayName
        }
        if let iconEmoji = iconEmoji {
            profile.anonymousIconEmoji = iconEmoji
        }
        profile.updatedAt = Date()

        myProfile = profile
        saveProfile(profile)

        print("✅ 匿名プロフィール更新: \(profile.anonymousDisplayName ?? "nil") - \(profile.anonymousIconEmoji ?? "nil")")

        // P2Pで同期
        if let manager = multipeerManager {
            manager.sendProfile(profile)
        }
    }

    /// 自分の匿名プロフィールを取得（設定されていない場合は生成）
    var myAnonymousDisplayName: String {
        if let anonName = myProfile?.anonymousDisplayName, !anonName.isEmpty {
            return anonName
        }
        return generateAnonymousName(for: UIDevice.current.name)
    }

    var myAnonymousIconEmoji: String {
        if let anonEmoji = myProfile?.anonymousIconEmoji, !anonEmoji.isEmpty {
            return anonEmoji
        }
        let seed = UIDevice.current.name.hash
        let emojiIndex = abs(seed) % availableEmojis.count
        return availableEmojis[emojiIndex]
    }

    // 他のユーザーから受信したプロフィールを保存
    func receiveProfile(_ profile: UserProfile) {
        // 自分のプロフィールは受信しない
        if profile.deviceName == UIDevice.current.name {
            return
        }

        // メモリ上のキャッシュを更新
        profiles[profile.deviceName] = profile

        // データベースにも保存
        saveProfile(profile)

        print("✅ 他ユーザーのプロフィールを保存: \(profile.displayName) (\(profile.deviceName))")
    }
}
