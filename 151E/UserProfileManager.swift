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

struct UserProfile: Codable, Identifiable {
    let id: String // deviceName
    var deviceName: String
    var displayName: String
    var iconEmoji: String
    var createdAt: Date
    var updatedAt: Date
    
    init(deviceName: String, displayName: String, iconEmoji: String, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = deviceName
        self.deviceName = deviceName
        self.displayName = displayName
        self.iconEmoji = iconEmoji
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - User Profile Manager

@MainActor
class UserProfileManager: ObservableObject {
    static let shared = UserProfileManager()
    
    @Published var myProfile: UserProfile?
    @Published var profiles: [String: UserProfile] = [:] // deviceName -> Profile
    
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
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        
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
    
    func updateMyProfile(displayName: String? = nil, iconEmoji: String? = nil) {
        guard var profile = myProfile else { return }
        
        if let displayName = displayName {
            profile.displayName = displayName
        }
        if let iconEmoji = iconEmoji {
            profile.iconEmoji = iconEmoji
        }
        profile.updatedAt = Date()
        
        saveProfile(profile)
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
        return String(deviceName.prefix(6))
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
}
