import Foundation
import SwiftData
import Combine

// MARK: - Star Transaction Model

@Model
class StarTransaction {
    @Attribute(.unique) var id: UUID
    var amount: Int
    var type: String // "earn" or "spend"
    var reason: String
    var timestamp: Date

    init(amount: Int, type: String, reason: String) {
        self.id = UUID()
        self.amount = amount
        self.type = type
        self.reason = reason
        self.timestamp = Date()
    }
}

// MARK: - Shop Item Model

struct ShopItem: Identifiable, Codable {
    let id: String
    let name: String
    let description: String
    let price: Int
    let icon: String
    let category: ShopCategory
    var isPurchased: Bool = false

    enum ShopCategory: String, Codable, CaseIterable {
        case advertisement = "広告"
        case customization = "カスタマイズ"
        case boost = "ブースト"
    }
}

// MARK: - Earning Reason

enum StarEarningReason: String {
    case threadJoin = "スレッド参加"
    case messageSent = "メッセージ送信"
    case adBoostedByOthers = "広告ブースト獲得"
    case dailyBonus = "デイリーボーナス"
    case friendAdded = "フレンド追加"
    case firstLaunch = "初回起動ボーナス"
}

// MARK: - Spending Reason

enum StarSpendingReason: String {
    case adCreation = "広告作成"
    case threadExtension = "スレッド延長"
    case emojiPack = "絵文字パック"
    case premiumTheme = "プレミアムテーマ"
}

// MARK: - Shop Manager

@MainActor
class ShopManager: ObservableObject {
    static let shared = ShopManager()

    @Published var starBalance: Int = 0
    @Published var transactions: [StarTransaction] = []
    @Published var purchasedItems: Set<String> = []
    @Published var lastDailyBonusDate: Date?

    private var modelContainer: ModelContainer?
    private var modelContext: ModelContext?

    // MARK: - テーマ設定
    @Published var currentTheme: AquariumTheme = .default
    @Published var starMultiplierExpiry: Date?

    // テーマ定義
    enum AquariumTheme: String, CaseIterable, Codable {
        case `default` = "default"
        case ocean = "theme_ocean"
        case sunset = "theme_sunset"
        case sakura = "theme_sakura"

        var displayName: String {
            switch self {
            case .default: return "デフォルト"
            case .ocean: return "オーシャン"
            case .sunset: return "サンセット"
            case .sakura: return "桜"
            }
        }
    }

    // ショップアイテム定義
    let shopItems: [ShopItem] = [
        // 広告関連
        ShopItem(
            id: "ad_create",
            name: "広告作成権",
            description: "新しい広告を1つ作成できます",
            price: 10,
            icon: "megaphone.fill",
            category: .advertisement
        ),
        ShopItem(
            id: "ad_boost_power",
            name: "ブーストパワー",
            description: "広告のリーチを2倍にします",
            price: 20,
            icon: "bolt.fill",
            category: .advertisement
        ),
        ShopItem(
            id: "ad_priority",
            name: "優先表示",
            description: "広告を上位に表示します（24時間）",
            price: 15,
            icon: "arrow.up.circle.fill",
            category: .advertisement
        ),
        ShopItem(
            id: "ad_extended_ttl",
            name: "有効期限延長",
            description: "広告の有効期限を7日間延長",
            price: 25,
            icon: "calendar.badge.plus",
            category: .advertisement
        ),

        // カスタマイズ
        ShopItem(
            id: "emoji_pack_animals",
            name: "動物絵文字パック",
            description: "20種類の動物絵文字を解放",
            price: 50,
            icon: "hare.fill",
            category: .customization
        ),
        ShopItem(
            id: "emoji_pack_food",
            name: "食べ物絵文字パック",
            description: "20種類の食べ物絵文字を解放",
            price: 50,
            icon: "fork.knife",
            category: .customization
        ),
        ShopItem(
            id: "emoji_pack_nature",
            name: "自然絵文字パック",
            description: "20種類の自然絵文字を解放",
            price: 50,
            icon: "leaf.fill",
            category: .customization
        ),
        ShopItem(
            id: "theme_ocean",
            name: "オーシャンテーマ",
            description: "水槽を深海スタイルに変更",
            price: 100,
            icon: "water.waves",
            category: .customization
        ),
        ShopItem(
            id: "theme_sunset",
            name: "サンセットテーマ",
            description: "水槽を夕焼けスタイルに変更",
            price: 100,
            icon: "sun.horizon.fill",
            category: .customization
        ),
        ShopItem(
            id: "theme_sakura",
            name: "桜テーマ",
            description: "水槽を桜舞う春スタイルに変更",
            price: 120,
            icon: "sparkles",
            category: .customization
        ),
        ShopItem(
            id: "fish_skin_golden",
            name: "金色の魚スキン",
            description: "自分のスレッド魚を金色に装飾",
            price: 80,
            icon: "fish.fill",
            category: .customization
        ),
        ShopItem(
            id: "profile_frame",
            name: "プロフィール枠",
            description: "プロフィールに特別な枠を追加",
            price: 60,
            icon: "person.crop.square.fill",
            category: .customization
        ),

        // ブースト
        ShopItem(
            id: "super_boost",
            name: "スーパーブースト",
            description: "広告を全フレンドに即時配信",
            price: 30,
            icon: "flame.fill",
            category: .boost
        ),
        ShopItem(
            id: "star_multiplier",
            name: "スター2倍",
            description: "獲得スターが2倍になる（1日）",
            price: 40,
            icon: "star.fill",
            category: .boost
        )
    ]

    private init() {
        setupContainer()
        loadData()
    }

    private func setupContainer() {
        let schema = Schema([StarTransaction.self])
        let configuration = ModelConfiguration("StarStore", schema: schema, isStoredInMemoryOnly: false)

        do {
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
            modelContext = ModelContext(modelContainer!)
            print("✅ ショップストレージを初期化")
        } catch {
            print("❌ ショップストレージの初期化エラー: \(error)")
        }
    }

    private func loadData() {
        // 残高と購入済みアイテムを読み込み
        starBalance = UserDefaults.standard.integer(forKey: "star_balance")
        if let purchased = UserDefaults.standard.stringArray(forKey: "purchased_items") {
            purchasedItems = Set(purchased)
        }
        if let lastBonus = UserDefaults.standard.object(forKey: "last_daily_bonus") as? Date {
            lastDailyBonusDate = lastBonus
        }

        // テーマ読み込み
        if let themeRaw = UserDefaults.standard.string(forKey: "current_theme"),
           let theme = AquariumTheme(rawValue: themeRaw) {
            currentTheme = theme
        }

        // スター2倍の有効期限を読み込み
        if let expiry = UserDefaults.standard.object(forKey: "star_multiplier_expiry") as? Date {
            if expiry > Date() {
                starMultiplierExpiry = expiry
            } else {
                // 期限切れなら削除
                UserDefaults.standard.removeObject(forKey: "star_multiplier_expiry")
            }
        }

        // 初回起動ボーナス
        if !UserDefaults.standard.bool(forKey: "first_launch_bonus_given") {
            earnStars(amount: 50, reason: .firstLaunch)
            UserDefaults.standard.set(true, forKey: "first_launch_bonus_given")
        }

        loadTransactions()
    }

    private func loadTransactions() {
        guard let context = modelContext else { return }

        do {
            let descriptor = FetchDescriptor<StarTransaction>(
                sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
            )
            transactions = try context.fetch(descriptor)
        } catch {
            print("❌ 取引履歴読み込みエラー: \(error)")
        }
    }

    private func saveBalance() {
        UserDefaults.standard.set(starBalance, forKey: "star_balance")
        UserDefaults.standard.set(Array(purchasedItems), forKey: "purchased_items")
    }

    // MARK: - Earning Stars

    func earnStars(amount: Int, reason: StarEarningReason) {
        // スター2倍が有効かチェック
        let finalAmount = isStarMultiplierActive ? amount * 2 : amount
        starBalance += finalAmount
        saveBalance()

        let reasonText = isStarMultiplierActive ? "\(reason.rawValue) (2倍ボーナス)" : reason.rawValue
        let transaction = StarTransaction(amount: finalAmount, type: "earn", reason: reasonText)
        saveTransaction(transaction)

        print("⭐️ +\(finalAmount) スター獲得: \(reasonText) (残高: \(starBalance))")
    }

    // MARK: - Spending Stars

    func spendStars(amount: Int, reason: StarSpendingReason) -> Bool {
        guard starBalance >= amount else {
            print("❌ スター不足: 必要 \(amount), 所持 \(starBalance)")
            return false
        }

        starBalance -= amount
        saveBalance()

        let transaction = StarTransaction(amount: -amount, type: "spend", reason: reason.rawValue)
        saveTransaction(transaction)

        print("⭐️ -\(amount) スター消費: \(reason.rawValue) (残高: \(starBalance))")
        return true
    }

    // MARK: - Shop Purchase

    func purchaseItem(_ itemId: String) -> Bool {
        guard let item = shopItems.first(where: { $0.id == itemId }) else {
            print("❌ アイテムが見つかりません: \(itemId)")
            return false
        }

        // 既に購入済み（消耗品でない場合）
        if purchasedItems.contains(itemId) && !isConsumable(itemId) {
            print("❌ 既に購入済み: \(item.name)")
            return false
        }

        // スター不足
        guard starBalance >= item.price else {
            print("❌ スター不足: 必要 \(item.price), 所持 \(starBalance)")
            return false
        }

        starBalance -= item.price
        saveBalance()

        // 消耗品でなければ購入済みに追加
        if !isConsumable(itemId) {
            purchasedItems.insert(itemId)
            saveBalance()
        }

        let transaction = StarTransaction(amount: -item.price, type: "spend", reason: "購入: \(item.name)")
        saveTransaction(transaction)

        print("🛒 アイテム購入: \(item.name) (-\(item.price)スター)")
        return true
    }

    private func isConsumable(_ itemId: String) -> Bool {
        // 広告作成権やスーパーブースト、スター2倍は消耗品
        return itemId.hasPrefix("ad_") || itemId == "super_boost" || itemId == "star_multiplier"
    }

    private func saveTransaction(_ transaction: StarTransaction) {
        guard let context = modelContext else { return }

        context.insert(transaction)

        do {
            try context.save()
            transactions.insert(transaction, at: 0)
        } catch {
            print("❌ 取引保存エラー: \(error)")
        }
    }

    // MARK: - Daily Bonus

    func claimDailyBonus() -> Bool {
        let today = Calendar.current.startOfDay(for: Date())

        if let lastBonus = lastDailyBonusDate {
            let lastBonusDay = Calendar.current.startOfDay(for: lastBonus)
            if lastBonusDay == today {
                print("⚠️ 今日のデイリーボーナスは既に受け取り済み")
                return false
            }
        }

        lastDailyBonusDate = Date()
        UserDefaults.standard.set(lastDailyBonusDate, forKey: "last_daily_bonus")

        earnStars(amount: 10, reason: .dailyBonus)
        return true
    }

    var canClaimDailyBonus: Bool {
        guard let lastBonus = lastDailyBonusDate else { return true }
        let today = Calendar.current.startOfDay(for: Date())
        let lastBonusDay = Calendar.current.startOfDay(for: lastBonus)
        return lastBonusDay != today
    }

    // MARK: - Check Affordability

    func canAfford(_ itemId: String) -> Bool {
        guard let item = shopItems.first(where: { $0.id == itemId }) else { return false }
        return starBalance >= item.price
    }

    func canAfford(amount: Int) -> Bool {
        return starBalance >= amount
    }

    // MARK: - テーマ機能

    /// テーマを設定（購入済みのテーマのみ）
    func setTheme(_ theme: AquariumTheme) {
        // デフォルトテーマは常に使用可能
        if theme == .default || purchasedItems.contains(theme.rawValue) {
            currentTheme = theme
            UserDefaults.standard.set(theme.rawValue, forKey: "current_theme")
            print("🎨 テーマを変更: \(theme.displayName)")
        }
    }

    /// テーマが使用可能か
    func isThemeAvailable(_ theme: AquariumTheme) -> Bool {
        return theme == .default || purchasedItems.contains(theme.rawValue)
    }

    // MARK: - 絵文字パック機能

    /// 絵文字パックが解放済みか
    func isEmojiPackUnlocked(_ packId: String) -> Bool {
        return purchasedItems.contains(packId)
    }

    /// 動物絵文字（購入後に解放）
    var animalEmojis: [String] {
        guard purchasedItems.contains("emoji_pack_animals") else { return [] }
        return ["🐶", "🐱", "🐭", "🐹", "🐰", "🦊", "🐻", "🐼", "🐨", "🐯",
                "🦁", "🐮", "🐷", "🐸", "🐵", "🐔", "🐧", "🐦", "🐤", "🦆"]
    }

    /// 食べ物絵文字（購入後に解放）
    var foodEmojis: [String] {
        guard purchasedItems.contains("emoji_pack_food") else { return [] }
        return ["🍎", "🍊", "🍋", "🍇", "🍓", "🍑", "🍒", "🥝", "🍅", "🥕",
                "🍕", "🍔", "🍟", "🌭", "🍿", "🍩", "🍪", "🎂", "🍰", "🍫"]
    }

    /// 自然絵文字（購入後に解放）
    var natureEmojis: [String] {
        guard purchasedItems.contains("emoji_pack_nature") else { return [] }
        return ["🌸", "🌺", "🌻", "🌹", "🌷", "🌱", "🌿", "🍀", "🍁", "🍂",
                "🌴", "🌵", "🌾", "🌊", "⭐️", "🌙", "☀️", "🌈", "❄️", "💧"]
    }

    /// 全ての解放済み絵文字を取得
    var allUnlockedEmojis: [String] {
        return animalEmojis + foodEmojis + natureEmojis
    }

    // MARK: - 金色の魚スキン

    /// 金色の魚スキンが有効か
    var hasGoldenFishSkin: Bool {
        return purchasedItems.contains("fish_skin_golden")
    }

    // MARK: - プロフィール枠

    /// プロフィール枠が有効か
    var hasProfileFrame: Bool {
        return purchasedItems.contains("profile_frame")
    }

    // MARK: - スター2倍機能

    /// スター2倍を有効化（1日間）
    func activateStarMultiplier() {
        let expiry = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        starMultiplierExpiry = expiry
        UserDefaults.standard.set(expiry, forKey: "star_multiplier_expiry")
        print("⭐️ スター2倍を有効化（期限: \(expiry)）")
    }

    /// スター2倍が有効か
    var isStarMultiplierActive: Bool {
        guard let expiry = starMultiplierExpiry else { return false }
        return expiry > Date()
    }

    /// スター2倍の残り時間（秒）
    var starMultiplierRemainingTime: TimeInterval? {
        guard let expiry = starMultiplierExpiry, expiry > Date() else { return nil }
        return expiry.timeIntervalSince(Date())
    }
}
