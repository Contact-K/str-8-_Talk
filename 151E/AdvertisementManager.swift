import Foundation
import SwiftData
import Combine
import CryptoKit
import UIKit

// MARK: - Advertisement Models

@Model
class StoredAdvertisement {
    @Attribute(.unique) var id: UUID
    var title: String
    var content: String
    var businessName: String
    var businessPublicKey: Data
    var categoryRawValue: String
    var imageURL: String?
    var couponCode: String?
    var expiresAt: Date
    var createdAt: Date
    var maxRadius: Double // メートル
    var viewCount: Int
    var boostCount: Int
    var signature: Data
    
    init(
        id: UUID,
        title: String,
        content: String,
        businessName: String,
        businessPublicKey: Data,
        category: AdCategory,
        imageURL: String? = nil,
        couponCode: String? = nil,
        expiresAt: Date,
        maxRadius: Double,
        signature: Data
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.businessName = businessName
        self.businessPublicKey = businessPublicKey
        self.categoryRawValue = category.rawValue
        self.imageURL = imageURL
        self.couponCode = couponCode
        self.expiresAt = expiresAt
        self.createdAt = Date()
        self.maxRadius = maxRadius
        self.viewCount = 0
        self.boostCount = 0
        self.signature = signature
    }
    
    var category: AdCategory {
        AdCategory(rawValue: categoryRawValue) ?? .other
    }
    
    func toAdvertisement() -> Advertisement {
        Advertisement(
            id: id,
            title: title,
            content: content,
            businessName: businessName,
            businessPublicKey: businessPublicKey,
            category: category,
            imageURL: imageURL,
            couponCode: couponCode,
            expiresAt: expiresAt,
            createdAt: createdAt,
            maxRadius: maxRadius,
            viewCount: viewCount,
            boostCount: boostCount,
            signature: signature
        )
    }
}

struct Advertisement: Identifiable, Codable {
    let id: UUID
    var title: String
    var content: String
    var businessName: String
    var businessPublicKey: Data
    var category: AdCategory
    var imageURL: String?
    var thumbnailData: Data?  // 圧縮されたサムネイル画像
    var couponCode: String?
    var expiresAt: Date
    var createdAt: Date
    var maxRadius: Double
    var viewCount: Int
    var boostCount: Int
    var signature: Data
    var isBoosted: Bool = false
    var boostedBy: [String] = [] // ブーストしたユーザーのデバイス名
    var isOwned: Bool = false // 自分が作成した広告かどうか
    
    var isExpired: Bool {
        Date() > expiresAt
    }
    
    var timeRemaining: String {
        let remaining = expiresAt.timeIntervalSinceNow
        if remaining <= 0 { return "期限切れ" }
        
        let hours = Int(remaining / 3600)
        if hours < 24 {
            return "\(hours)時間"
        } else {
            let days = hours / 24
            return "\(days)日"
        }
    }
    
    var engagementScore: Int {
        viewCount + (boostCount * 10) // ブーストは閲覧の10倍の重み
    }
}

enum AdCategory: String, Codable, CaseIterable {
    case restaurant = "飲食店"
    case retail = "小売店"
    case service = "サービス"
    case event = "イベント"
    case real_estate = "不動産"
    case other = "その他"

    var icon: String {
        switch self {
        case .restaurant: return "fork.knife"
        case .retail: return "bag.fill"
        case .service: return "wrench.and.screwdriver.fill"
        case .event: return "calendar.badge.exclamationmark"
        case .real_estate: return "house.fill"
        case .other: return "square.grid.2x2.fill"
        }
    }

    var emoji: String {
        switch self {
        case .restaurant: return "🍽️"
        case .retail: return "🛍️"
        case .service: return "🔧"
        case .event: return "🎉"
        case .real_estate: return "🏠"
        case .other: return "📦"
        }
    }

    var color: String {
        switch self {
        case .restaurant: return "orange"
        case .retail: return "blue"
        case .service: return "green"
        case .event: return "purple"
        case .real_estate: return "brown"
        case .other: return "gray"
        }
    }
}

// MARK: - Advertisement Boost

struct AdBoost: Codable, Identifiable {
    let id: UUID
    let advertisementID: UUID
    let boosterDeviceName: String
    let boosterPublicKey: Data
    let timestamp: Date
    let signature: Data
    
    init(advertisementID: UUID, boosterDeviceName: String, boosterPublicKey: Data, signature: Data) {
        self.id = UUID()
        self.advertisementID = advertisementID
        self.boosterDeviceName = boosterDeviceName
        self.boosterPublicKey = boosterPublicKey
        self.timestamp = Date()
        self.signature = signature
    }
}

// MARK: - Sponsor Credit

struct SponsorCredit: Codable {
    let businessPublicKey: Data
    var credits: Int
    var lastPurchaseDate: Date
    
    mutating func deductCredits(_ amount: Int) -> Bool {
        guard credits >= amount else { return false }
        credits -= amount
        return true
    }
}

// MARK: - Advertisement Manager

@MainActor
class AdvertisementManager: ObservableObject {
    static let shared = AdvertisementManager()
    
    @Published var advertisements: [Advertisement] = []
    @Published var subscribedCategories: Set<AdCategory> = []
    @Published var mutedBusinesses: Set<String> = [] // ビジネス名でミュート
    @Published var dailyAdLimit: Int = 50 // 1日あたりの広告表示上限
    @Published var todayViewCount: Int = 0
    
    private var modelContainer: ModelContainer?
    private var modelContext: ModelContext?
    private let cryptoManager = CryptoManager.shared
    
    // レート制限
    private var businessDailyLimits: [String: (date: Date, count: Int)] = [:]
    private let maxAdsPerBusinessPerDay = 5
    
    private init() {
        setupContainer()
        loadAdvertisements()
        loadSubscribedCategories()
    }
    
    private func setupContainer() {
        let schema = Schema([StoredAdvertisement.self])
        let configuration = ModelConfiguration("AdvertisementStore", schema: schema, isStoredInMemoryOnly: false)

        do {
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
            if let container = modelContainer {
                modelContext = ModelContext(container)
                print("✅ 広告ストレージを初期化")
            }
        } catch {
            print("❌ 広告ストレージの初期化エラー: \(error)")
            // フォールバック: インメモリで動作
            do {
                let fallbackConfig = ModelConfiguration("AdvertisementStore", schema: schema, isStoredInMemoryOnly: true)
                modelContainer = try ModelContainer(for: schema, configurations: [fallbackConfig])
                if let container = modelContainer {
                    modelContext = ModelContext(container)
                    print("⚠️ 広告ストレージ: インメモリモードで初期化")
                }
            } catch {
                print("❌ 広告ストレージ: インメモリ初期化も失敗: \(error)")
            }
        }
    }
    
    // MARK: - Advertisement Operations
    
    func loadAdvertisements() {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredAdvertisement>(
                sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
            )
            let stored = try context.fetch(descriptor)
            
            // 期限切れでない広告のみ
            advertisements = stored
                .map { $0.toAdvertisement() }
                .filter { !$0.isExpired }
            
            print("✅ \(advertisements.count)件の広告を読み込み")
        } catch {
            print("❌ 広告読み込みエラー: \(error)")
        }
    }
    
    func receiveAdvertisement(_ ad: Advertisement, isLocal: Bool = false) {
        guard let context = modelContext else { return }

        // 期限切れチェック
        guard !ad.isExpired else {
            print("⏰ 期限切れ広告を拒否")
            return
        }

        // ミュートチェック（ローカル作成の広告はスキップ）
        if !isLocal && mutedBusinesses.contains(ad.businessName) {
            print("🔇 ミュート済みビジネスの広告を拒否")
            return
        }

        // カテゴリ購読チェック（ローカル作成の広告はスキップ）
        if !isLocal && !subscribedCategories.contains(ad.category) {
            print("📭 未購読カテゴリの広告を拒否")
            return
        }

        // レート制限チェック（ローカル作成の広告はスキップ）
        if !isLocal && !checkRateLimit(for: ad.businessName) {
            print("⚠️ レート制限により広告を拒否")
            return
        }

        // 署名検証（ローカル作成の広告はスキップ）
        if !isLocal && !verifyAdvertisement(ad) {
            print("❌ 広告署名検証失敗")
            return
        }

        // 重複チェック
        if advertisements.contains(where: { $0.id == ad.id }) {
            print("ℹ️ 広告は既に受信済み")
            return
        }

        // 受信した広告のブースト状態をリセット（受信者は未ブースト状態で受け取る）
        var receivedAd = ad
        if !isLocal {
            receivedAd.isBoosted = false
            receivedAd.boostedBy = []
            receivedAd.isOwned = false
        }

        // 保存
        let stored = StoredAdvertisement(
            id: receivedAd.id,
            title: receivedAd.title,
            content: receivedAd.content,
            businessName: receivedAd.businessName,
            businessPublicKey: receivedAd.businessPublicKey,
            category: receivedAd.category,
            imageURL: receivedAd.imageURL,
            couponCode: receivedAd.couponCode,
            expiresAt: receivedAd.expiresAt,
            maxRadius: receivedAd.maxRadius,
            signature: receivedAd.signature
        )

        context.insert(stored)

        do {
            try context.save()
            advertisements.insert(receivedAd, at: 0)
            // UI更新をトリガー
            objectWillChange.send()
            print("✅ 広告を受信: \(receivedAd.title)")
        } catch {
            print("❌ 広告保存エラー: \(error)")
        }
    }
    
    private func verifyAdvertisement(_ ad: Advertisement) -> Bool {
        let dataToSign = "\(ad.title)\(ad.content)\(ad.businessName)\(ad.expiresAt.timeIntervalSince1970)"
        return cryptoManager.verifySignature(ad.signature, for: dataToSign, publicKeyData: ad.businessPublicKey)
    }
    
    private func checkRateLimit(for businessName: String) -> Bool {
        let today = Calendar.current.startOfDay(for: Date())
        
        if let limit = businessDailyLimits[businessName] {
            if Calendar.current.isDate(limit.date, inSameDayAs: today) {
                return limit.count < maxAdsPerBusinessPerDay
            }
        }
        
        businessDailyLimits[businessName] = (date: today, count: 1)
        return true
    }
    
    func incrementViewCount(_ adID: UUID) {
        guard let index = advertisements.firstIndex(where: { $0.id == adID }) else { return }
        
        advertisements[index].viewCount += 1
        todayViewCount += 1
        
        // ストレージも更新
        updateAdvertisementInStorage(advertisements[index])
    }
    
    private func updateAdvertisementInStorage(_ ad: Advertisement) {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredAdvertisement>(
                predicate: #Predicate { $0.id == ad.id }
            )
            let stored = try context.fetch(descriptor)
            
            if let storedAd = stored.first {
                storedAd.viewCount = ad.viewCount
                storedAd.boostCount = ad.boostCount
                try context.save()
            }
        } catch {
            print("❌ 広告更新エラー: \(error)")
        }
    }
    
    func cleanupExpiredAds() {
        guard let context = modelContext else { return }
        
        do {
            let descriptor = FetchDescriptor<StoredAdvertisement>()
            let allAds = try context.fetch(descriptor)
            
            let now = Date()
            var deletedCount = 0
            
            for ad in allAds {
                if now > ad.expiresAt {
                    context.delete(ad)
                    deletedCount += 1
                }
            }
            
            if deletedCount > 0 {
                try context.save()
                advertisements.removeAll { $0.isExpired }
                print("🧹 期限切れ広告を削除: \(deletedCount)件")
            }
        } catch {
            print("❌ 広告クリーンアップエラー: \(error)")
        }
    }
    
    // MARK: - Boost Operations
    
    func boostAdvertisement(_ adID: UUID, via multipeerManager: MultipeerManager? = nil) -> AdBoost? {
        guard let index = advertisements.firstIndex(where: { $0.id == adID }) else { return nil }
        
        let deviceName = UIDevice.current.name
        
        // 既にブーストしていないかチェック
        if advertisements[index].boostedBy.contains(deviceName) {
            print("⚠️ 既にブースト済み")
            return nil
        }
        
        // ブースト情報を作成
        let dataToSign = "\(adID.uuidString)\(deviceName)\(Date().timeIntervalSince1970)"
        guard let signature = cryptoManager.signMessage(dataToSign) else {
            print("❌ ブースト署名失敗")
            return nil
        }
        
        let boost = AdBoost(
            advertisementID: adID,
            boosterDeviceName: deviceName,
            boosterPublicKey: cryptoManager.publicKey.rawRepresentation,
            signature: signature
        )
        
        // ローカルで更新
        advertisements[index].boostCount += 1
        advertisements[index].boostedBy.append(deviceName)
        advertisements[index].isBoosted = true

        updateAdvertisementInStorage(advertisements[index])

        // P2Pでフレンドにのみ広告とブーストを送信
        if let multipeerManager = multipeerManager {
            // 自分が作成した広告の場合、フレンドにのみ送信
            if advertisements[index].isOwned {
                // isOwnedフラグを外して送信（受信者には作成者情報は不要）
                var adToSend = advertisements[index]
                adToSend.isOwned = false
                multipeerManager.sendAdvertisementToFriends(adToSend)
            }
            multipeerManager.sendAdBoost(boost)
        }

        print("📣 広告をブースト: \(advertisements[index].title)")
        return boost
    }
    
    // MARK: - 広告作成

    /// 広告作成に必要なスター数
    static let adCreationCost: Int = 10

    /// 広告作成可能かチェック（スター残高確認）
    func canCreateAdvertisement() -> Bool {
        return ShopManager.shared.canAfford(amount: Self.adCreationCost)
    }

    func createAdvertisement(
        title: String,
        content: String,
        businessName: String,
        category: AdCategory,
        imageURL: String? = nil,
        thumbnailData: Data? = nil,
        couponCode: String? = nil,
        expiresAt: Date,
        maxRadius: Double,
        via multipeerManager: MultipeerManager? = nil
    ) -> Advertisement? {
        // スター消費チェック
        guard ShopManager.shared.spendStars(amount: Self.adCreationCost, reason: .adCreation) else {
            print("❌ 広告作成失敗: スター不足（必要: \(Self.adCreationCost)）")
            return nil
        }

        // 署名を作成
        let dataToSign = "\(title)\(content)\(businessName)\(expiresAt.timeIntervalSince1970)"
        guard let signature = cryptoManager.signMessage(dataToSign) else {
            print("❌ 広告署名失敗")
            return nil
        }

        var advertisement = Advertisement(
            id: UUID(),
            title: title,
            content: content,
            businessName: businessName,
            businessPublicKey: cryptoManager.publicKey.rawRepresentation,
            category: category,
            imageURL: imageURL,
            thumbnailData: thumbnailData,
            couponCode: couponCode,
            expiresAt: expiresAt,
            createdAt: Date(),
            maxRadius: maxRadius,
            viewCount: 0,
            boostCount: 0,
            signature: signature
        )

        // 自分が作成した広告としてマーク
        advertisement.isOwned = true

        // ローカルに保存（isLocal=trueで購読チェックをスキップ）
        // 自動送信は行わない（ブースト時に初めて送信される）
        receiveAdvertisement(advertisement, isLocal: true)

        print("✅ 広告を作成: \(title)")
        return advertisement
    }
    
    func receiveBoost(_ boost: AdBoost) {
        guard let index = advertisements.firstIndex(where: { $0.id == boost.advertisementID }) else {
            return
        }
        
        // 重複チェック
        if advertisements[index].boostedBy.contains(boost.boosterDeviceName) {
            return
        }
        
        // ブースト情報を検証
        let dataToSign = "\(boost.advertisementID.uuidString)\(boost.boosterDeviceName)\(boost.timestamp.timeIntervalSince1970)"
        guard cryptoManager.verifySignature(boost.signature, for: dataToSign, publicKeyData: boost.boosterPublicKey) else {
            print("❌ ブースト署名検証失敗")
            return
        }
        
        advertisements[index].boostCount += 1
        advertisements[index].boostedBy.append(boost.boosterDeviceName)

        // 自分が作成した広告が他の人にブーストされた場合、スターを獲得
        if advertisements[index].isOwned {
            ShopManager.shared.earnStars(amount: 3, reason: .adBoostedByOthers)
        }

        updateAdvertisementInStorage(advertisements[index])

        print("📥 ブースト受信: \(advertisements[index].title)")
    }
    
    // MARK: - Subscription Management
    
    func subscribeToCategory(_ category: AdCategory) {
        subscribedCategories.insert(category)
        saveSubscribedCategories()
    }
    
    func unsubscribeFromCategory(_ category: AdCategory) {
        subscribedCategories.remove(category)
        saveSubscribedCategories()
    }
    
    private func saveSubscribedCategories() {
        let categories = subscribedCategories.map { $0.rawValue }
        UserDefaults.standard.set(categories, forKey: "subscribedAdCategories")
    }
    
    private func loadSubscribedCategories() {
        if let saved = UserDefaults.standard.array(forKey: "subscribedAdCategories") as? [String] {
            subscribedCategories = Set(saved.compactMap { AdCategory(rawValue: $0) })
        } else {
            // デフォルトはすべて購読
            subscribedCategories = Set(AdCategory.allCases)
        }
    }
    
    func muteBusinesses(_ businessName: String) {
        mutedBusinesses.insert(businessName)
        advertisements.removeAll { $0.businessName == businessName }
        saveMutedBusinesses()
    }
    
    func unmuteBusinesses(_ businessName: String) {
        mutedBusinesses.remove(businessName)
        saveMutedBusinesses()
    }
    
    private func saveMutedBusinesses() {
        UserDefaults.standard.set(Array(mutedBusinesses), forKey: "mutedBusinesses")
    }
    
    // MARK: - Filtering
    
    func filteredAdvertisements(category: AdCategory? = nil, sortBy: AdSortOrder = .newest) -> [Advertisement] {
        var filtered = advertisements
        
        if let category = category {
            filtered = filtered.filter { $0.category == category }
        }
        
        switch sortBy {
        case .newest:
            filtered.sort { $0.createdAt > $1.createdAt }
        case .engagement:
            filtered.sort { $0.engagementScore > $1.engagementScore }
        case .expiresoon:
            filtered.sort { $0.expiresAt < $1.expiresAt }
        }
        
        return filtered
    }
}

enum AdSortOrder {
    case newest
    case engagement
    case expiresoon
}

// MARK: - AdvertisementManager Extension for UI

extension AdvertisementManager {
    /// 未閲覧の広告数（バッジ表示用）
    var unviewedCount: Int {
        advertisements.filter { $0.viewCount == 0 }.count
    }
}
