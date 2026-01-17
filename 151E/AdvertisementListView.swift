import SwiftUI
import UIKit

// MARK: - 広告リストビュー（魚型切り抜きスポンサー投稿）

struct AdvertisementListView: View {
    @StateObject private var adManager = AdvertisementManager.shared
    @ObservedObject var multipeerManager: MultipeerManager
    @Binding var selectedCategory: AdCategory?
    @Binding var isFilterMode: Bool
    @State private var sortOrder: AdSortOrder = .newest
    @State private var searchText = ""
    @State private var showCreateAd = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                // 背景
                AdListBackground()
                    .ignoresSafeArea()
                
                VStack(spacing: 0) {
                    // ヘッダー
                    AdListHeader(
                        todayCount: adManager.todayViewCount,
                        dailyLimit: adManager.dailyAdLimit,
                        totalAds: adManager.advertisements.count,
                        onCreateAd: { showCreateAd = true },
                        showFilter: $isFilterMode
                    )
                    
                    // 検索バー
                    AdSearchBar(text: $searchText)
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    
                    // 広告リスト（魚型カード）
                    if filteredAds.isEmpty {
                        EmptyAdView()
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 16) {
                                ForEach(filteredAds) { ad in
                                    NavigationLink(destination: AdvertisementDetailView(advertisement: ad, multipeerManager: multipeerManager)) {
                                        FishAdCard(advertisement: ad)
                                    }
                                    .onAppear {
                                        adManager.incrementViewCount(ad.id)
                                    }
                                }
                            }
                            .padding()
                        }
                    }
                }
            }
            .navigationTitle("")
            .navigationBarHidden(true)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Picker("並び替え", selection: $sortOrder) {
                            Label("新着順", systemImage: "clock").tag(AdSortOrder.newest)
                            Label("人気順", systemImage: "heart.fill").tag(AdSortOrder.engagement)
                            Label("期限切れ順", systemImage: "hourglass").tag(AdSortOrder.expiresoon)
                        }
                        
                        Divider()
                        
                        Button(action: { showCreateAd = true }) {
                            Label("広告を作成", systemImage: "plus.circle")
                        }
                        
                        Divider()
                        
                        NavigationLink(destination: AdSettingsView()) {
                            Label("広告設定", systemImage: "gearshape")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundColor(.white)
                    }
                }
            }
            .sheet(isPresented: $showCreateAd) {
                CreateAdvertisementView(multipeerManager: multipeerManager)
            }
        }
    }
    
    private var filteredAds: [Advertisement] {
        var ads = adManager.filteredAdvertisements(category: selectedCategory, sortBy: sortOrder)
        
        // 検索フィルター
        if !searchText.isEmpty {
            ads = ads.filter { ad in
                ad.title.localizedCaseInsensitiveContains(searchText) ||
                ad.content.localizedCaseInsensitiveContains(searchText) ||
                ad.businessName.localizedCaseInsensitiveContains(searchText)
            }
        }
        
        return ads
    }
}

// MARK: - 検索バー

struct AdSearchBar: View {
    @Binding var text: String
    
    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.white.opacity(0.6))
            
            TextField("広告を検索...", text: $text)
                .foregroundColor(.white)
                .textFieldStyle(PlainTextFieldStyle())
            
            if !text.isEmpty {
                Button(action: { text = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.white.opacity(0.6))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - 背景

struct AdListBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.15, green: 0.08, blue: 0.05),
                Color(red: 0.10, green: 0.06, blue: 0.03),
                Color(red: 0.08, green: 0.05, blue: 0.02)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// MARK: - ヘッダー

struct AdListHeader: View {
    let todayCount: Int
    let dailyLimit: Int
    let totalAds: Int
    let onCreateAd: () -> Void
    @Binding var showFilter: Bool
    
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("スポンサー広告")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("地域のお店からのお知らせ")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                }
                
                Spacer()
                
                // 作成ボタン
                Button(action: onCreateAd) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundColor(.orange)
                }
                
                Button(action: { showFilter.toggle() }) {
                    Image(systemName: showFilter ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .font(.title2)
                        .foregroundColor(.white)
                }
                
                // 残り表示数
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "eye.fill")
                            .font(.caption)
                        Text("\(dailyLimit - todayCount)")
                            .font(.title3.weight(.bold))
                    }
                    .foregroundColor(todayCount >= dailyLimit ? .red : .orange)
                    Text("今日の残り")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.5))
                }
            }
            
            // 統計バー
            HStack(spacing: 16) {
                AdStatPill(icon: "megaphone.fill", label: "受信", value: totalAds, color: .orange)
                AdStatPill(icon: "eye", label: "表示", value: todayCount, color: .blue)
                AdStatPill(icon: "arrow.up.circle.fill", label: "ブースト可", value: max(0, totalAds - todayCount), color: .green)
            }
        }
        .padding(24)
        .background(
            LinearGradient(
                colors: [
                    Color.orange.opacity(0.3),
                    Color.orange.opacity(0.1)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }
}

struct AdStatPill: View {
    let icon: String
    let label: String
    let value: Int
    let color: Color
    
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
            Text(label)
                .font(.caption)
            Text("\(value)")
                .font(.caption.weight(.bold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color.opacity(0.3))
        .clipShape(Capsule())
    }
}

// MARK: - カテゴリフィルター

struct CategoryFilterBar: View {
    @Binding var selectedCategory: AdCategory?
    @ObservedObject var adManager: AdvertisementManager
    
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                // すべて
                CategoryChip(
                    title: "すべて",
                    icon: "square.grid.2x2",
                    isSelected: selectedCategory == nil,
                    count: adManager.advertisements.count,
                    color: .white
                ) {
                    selectedCategory = nil
                }
                
                // カテゴリ別
                ForEach(AdCategory.allCases, id: \.self) { category in
                    CategoryChip(
                        title: category.rawValue,
                        icon: category.icon,
                        isSelected: selectedCategory == category,
                        count: adManager.advertisements.filter { $0.category == category }.count,
                        color: categoryColor(category)
                    ) {
                        selectedCategory = category
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 12)
        }
        .background(Color.black.opacity(0.3))
    }
    
    private func categoryColor(_ category: AdCategory) -> Color {
        switch category.color {
        case "orange": return .orange
        case "blue": return .blue
        case "green": return .green
        case "purple": return .purple
        case "brown": return .brown
        default: return .gray
        }
    }
}

struct CategoryChip: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let count: Int
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption)
                Text(title)
                    .font(.caption.weight(.medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(isSelected ? Color.white.opacity(0.3) : Color.white.opacity(0.1))
                        .clipShape(Capsule())
                }
            }
            .foregroundColor(isSelected ? .white : .white.opacity(0.7))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? color.opacity(0.6) : Color.white.opacity(0.1))
            .clipShape(Capsule())
        }
    }
}

// MARK: - ピル型広告カード

struct FishAdCard: View {
    let advertisement: Advertisement

    // thumbnailDataまたはimageURLからのBase64デコードで画像を取得
    private var displayImage: UIImage? {
        if let data = advertisement.thumbnailData, let img = UIImage(data: data) {
            return img
        }
        // imageURLがBase64エンコードされた画像データの場合（既存広告との互換性）
        if let urlString = advertisement.imageURL,
           let data = Data(base64Encoded: urlString),
           let img = UIImage(data: data) {
            return img
        }
        return nil
    }

    var body: some View {
        HStack(spacing: 12) {
            // サムネイル画像エリア
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(categoryColor.opacity(0.2))
                    .frame(width: 80, height: 80)

                if let uiImage = displayImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 80, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    Image(systemName: advertisement.category.icon)
                        .font(.title)
                        .foregroundColor(categoryColor)
                }

                // 自分が作成した広告の場合バッジを表示
                if advertisement.isOwned {
                    VStack {
                        HStack {
                            Spacer()
                            Text("作成済")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(Color.blue)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        Spacer()
                    }
                    .frame(width: 80, height: 80)
                }
            }

            // 情報
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(advertisement.category.emoji)
                        .font(.caption)
                    Text(advertisement.businessName)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                }

                Text(advertisement.title)
                    .font(.headline)
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text(advertisement.content)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(2)

                // メタ情報
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        Image(systemName: "eye.fill")
                            .font(.caption2)
                        Text("\(advertisement.viewCount)")
                            .font(.caption2)
                    }
                    .foregroundColor(.white.opacity(0.5))

                    if advertisement.boostCount > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.caption2)
                            Text("\(advertisement.boostCount)")
                                .font(.caption2)
                        }
                        .foregroundColor(.orange)
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.caption2)
                        Text(advertisement.timeRemaining)
                            .font(.caption2)
                    }
                    .foregroundColor(advertisement.expiresAt.timeIntervalSinceNow < 86400 ? .red : .white.opacity(0.5))
                }
            }

            // 矢印
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.white.opacity(0.3))
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(
                    LinearGradient(
                        colors: [categoryColor.opacity(0.15), categoryColor.opacity(0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(categoryColor.opacity(0.3), lineWidth: 1)
                )
        )
    }

    private var categoryColor: Color {
        switch advertisement.category.color {
        case "orange": return .orange
        case "blue": return .blue
        case "green": return .green
        case "purple": return .purple
        case "brown": return .brown
        default: return .gray
        }
    }
}

// MARK: - 空の広告ビュー

struct EmptyAdView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "megaphone.fill")
                .font(.system(size: 64))
                .foregroundColor(.orange.opacity(0.5))
            
            Text("広告がありません")
                .font(.headline)
                .foregroundColor(.white)
            
            Text("新しい広告が届くとここに表示されます")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 広告詳細ビュー

struct AdvertisementDetailView: View {
    let advertisement: Advertisement
    @ObservedObject var adManager = AdvertisementManager.shared
    @ObservedObject var shopManager = ShopManager.shared
    @ObservedObject var multipeerManager: MultipeerManager
    @State private var showBoostConfirmation = false
    @State private var showInsufficientStarsAlert = false
    @Environment(\.dismiss) var dismiss

    /// ブーストに必要なスター数
    private static let boostCost: Int = 5

    /// 広告の画像を取得（thumbnailDataまたはBase64デコード）
    private var adDetailImage: UIImage? {
        // まずthumbnailDataをチェック
        if let data = advertisement.thumbnailData, let image = UIImage(data: data) {
            return image
        }
        // imageURLがBase64エンコードされている場合
        if let urlString = advertisement.imageURL,
           let data = Data(base64Encoded: urlString),
           let image = UIImage(data: data) {
            return image
        }
        return nil
    }

    var body: some View {
        ZStack {
            Color(red: 0.1, green: 0.08, blue: 0.05)
                .ignoresSafeArea()
            
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // ヘッダー
                    AdDetailHeader(advertisement: advertisement)
                    
                    // 画像
                    if let displayImage = adDetailImage {
                        Image(uiImage: displayImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(height: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .padding(.horizontal)
                    }
                    
                    // コンテンツ
                    Text(advertisement.content)
                        .font(.body)
                        .foregroundColor(.white.opacity(0.9))
                        .padding(.horizontal)
                    
                    // クーポン
                    if let coupon = advertisement.couponCode {
                        CouponCard(couponCode: coupon)
                    }
                    
                    // 統計
                    AdStatsCard(advertisement: advertisement)
                    
                    // ブーストボタン（スターコスト表示付き）
                    BoostButtonWithCost(
                        isBoosted: advertisement.isBoosted,
                        starBalance: shopManager.starBalance,
                        boostCost: Self.boostCost,
                        onBoost: {
                            if shopManager.canAfford(amount: Self.boostCost) {
                                showBoostConfirmation = true
                            } else {
                                showInsufficientStarsAlert = true
                            }
                        }
                    )
                    
                    // 詳細情報
                    AdInfoCard(advertisement: advertisement)
                }
                .padding()
            }
        }
        .navigationTitle("広告詳細")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("ブースト確認", isPresented: $showBoostConfirmation) {
            Button("フレンドにシェアする（\(Self.boostCost)⭐️消費）") {
                // スター消費
                if shopManager.spendStars(amount: Self.boostCost, reason: .adCreation) {
                    if let _ = adManager.boostAdvertisement(advertisement.id, via: multipeerManager) {
                        let generator = UINotificationFeedbackGenerator()
                        generator.notificationOccurred(.success)
                    }
                }
            }
            Button("キャンセル", role: .cancel) { }
        } message: {
            Text("この広告をフレンドにシェアしますか？\n\(Self.boostCost)⭐️を消費してブーストします。")
        }
        .alert("スター不足", isPresented: $showInsufficientStarsAlert) {
            Button("OK") { }
        } message: {
            Text("ブーストには\(Self.boostCost)⭐️必要です。\n現在の残高: \(shopManager.starBalance)⭐️")
        }
    }
}

struct AdDetailHeader: View {
    let advertisement: Advertisement
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: advertisement.category.icon)
                    .font(.title)
                    .foregroundColor(categoryColor)
                
                VStack(alignment: .leading) {
                    Text(advertisement.businessName)
                        .font(.headline)
                        .foregroundColor(.white)
                    Text(advertisement.category.rawValue)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
                
                Spacer()
            }
            
            Text(advertisement.title)
                .font(.title2.bold())
                .foregroundColor(.white)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.1))
        )
    }
    
    private var categoryColor: Color {
        switch advertisement.category.color {
        case "orange": return .orange
        case "blue": return .blue
        case "green": return .green
        case "purple": return .purple
        case "brown": return .brown
        default: return .gray
        }
    }
}

struct CouponCard: View {
    let couponCode: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("クーポンコード")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
            
            HStack {
                Text(couponCode)
                    .font(.system(.title3, design: .monospaced, weight: .bold))
                    .foregroundColor(.orange)
                
                Spacer()
                
                Button(action: {
                    UIPasteboard.general.string = couponCode
                    let generator = UIImpactFeedbackGenerator(style: .light)
                    generator.impactOccurred()
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                        Text("コピー")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.orange)
                    .clipShape(Capsule())
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.orange.opacity(0.15))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.orange.opacity(0.3), lineWidth: 1)
                )
        )
        .padding(.horizontal)
    }
}

struct AdStatsCard: View {
    let advertisement: Advertisement
    
    var body: some View {
        HStack(spacing: 0) {
            StatItem(icon: "eye.fill", label: "閲覧", value: "\(advertisement.viewCount)", color: .blue)
            Divider().background(Color.white.opacity(0.2)).frame(height: 40)
            StatItem(icon: "arrow.up.circle.fill", label: "ブースト", value: "\(advertisement.boostCount)", color: .orange)
            Divider().background(Color.white.opacity(0.2)).frame(height: 40)
            StatItem(icon: "clock", label: "残り時間", value: advertisement.timeRemaining, color: .green)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.1))
        )
        .padding(.horizontal)
    }
}

struct BoostButton: View {
    let isBoosted: Bool
    let onBoost: () -> Void

    var body: some View {
        Button(action: onBoost) {
            HStack {
                Image(systemName: isBoosted ? "checkmark.circle.fill" : "megaphone.fill")
                Text(isBoosted ? "ブースト済み" : "この広告をブーストする")
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding()
            .background(isBoosted ? Color.gray : Color.orange)
            .foregroundColor(.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .disabled(isBoosted)
        .padding(.horizontal)
    }
}

struct BoostButtonWithCost: View {
    let isBoosted: Bool
    let starBalance: Int
    let boostCost: Int
    let onBoost: () -> Void

    private var canAfford: Bool { starBalance >= boostCost }

    var body: some View {
        VStack(spacing: 8) {
            Button(action: onBoost) {
                HStack {
                    Image(systemName: isBoosted ? "checkmark.circle.fill" : "megaphone.fill")
                    Text(isBoosted ? "ブースト済み" : "この広告をブーストする")
                    if !isBoosted {
                        Spacer()
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill")
                                .font(.caption)
                            Text("\(boostCost)")
                                .font(.subheadline.bold())
                        }
                        .foregroundColor(canAfford ? .white : .red.opacity(0.8))
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding()
                .background(
                    isBoosted ? Color.gray :
                    (canAfford ? Color.orange : Color.orange.opacity(0.5))
                )
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .disabled(isBoosted)

            if !isBoosted && !canAfford {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                    Text("スター不足（所持: \(starBalance)⭐️）")
                        .font(.caption)
                }
                .foregroundColor(.red.opacity(0.8))
            }
        }
        .padding(.horizontal)
    }
}

struct AdInfoCard: View {
    let advertisement: Advertisement
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("詳細情報")
                .font(.headline)
                .foregroundColor(.white)
            
            InfoRow(label: "配信開始", value: advertisement.createdAt.formatted())
            InfoRow(label: "有効期限", value: advertisement.expiresAt.formatted())
            InfoRow(label: "配信範囲", value: "\(Int(advertisement.maxRadius))m")
            InfoRow(label: "エンゲージメント", value: "\(advertisement.engagementScore)")
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.1))
        )
        .padding(.horizontal)
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack {
            Text(label)
                .foregroundColor(.white.opacity(0.6))
            Spacer()
            Text(value)
                .foregroundColor(.white)
        }
        .font(.caption)
    }
}

// MARK: - 広告設定ビュー

struct AdSettingsView: View {
    @ObservedObject var adManager = AdvertisementManager.shared
    
    var body: some View {
        Form {
            Section("購読カテゴリ") {
                ForEach(AdCategory.allCases, id: \.self) { category in
                    Toggle(isOn: Binding(
                        get: { adManager.subscribedCategories.contains(category) },
                        set: { isOn in
                            if isOn {
                                adManager.subscribeToCategory(category)
                            } else {
                                adManager.unsubscribeFromCategory(category)
                            }
                        }
                    )) {
                        Label(category.rawValue, systemImage: category.icon)
                    }
                }
            }
            
            Section("表示制限") {
                Stepper("1日あたりの広告上限: \(adManager.dailyAdLimit)", value: $adManager.dailyAdLimit, in: 10...100, step: 10)
                
                HStack {
                    Text("今日の表示数")
                    Spacer()
                    Text("\(adManager.todayViewCount)")
                        .foregroundColor(.secondary)
                }
            }
            
            Section("ミュート済みビジネス") {
                if adManager.mutedBusinesses.isEmpty {
                    Text("なし")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(adManager.mutedBusinesses), id: \.self) { business in
                        HStack {
                            Text(business)
                            Spacer()
                            Button("解除") {
                                adManager.unmuteBusinesses(business)
                            }
                            .buttonStyle(.bordered)
                            .tint(.blue)
                        }
                    }
                }
            }
        }
        .navigationTitle("広告設定")
    }
}

#Preview("Ad List") {
    AdvertisementListView(
        multipeerManager: MultipeerManager(),
        selectedCategory: .constant(nil),
        isFilterMode: .constant(false)
    )
}

// MARK: - 広告作成ビュー

struct CreateAdvertisementView: View {
    @ObservedObject var multipeerManager: MultipeerManager
    @ObservedObject private var adManager = AdvertisementManager.shared
    @ObservedObject private var shopManager = ShopManager.shared
    @Environment(\.dismiss) var dismiss

    @State private var title = ""
    @State private var content = ""
    @State private var businessName = ""
    @State private var selectedCategory: AdCategory = .restaurant
    @State private var selectedImage: UIImage?
    @State private var showImagePicker = false
    @State private var couponCode = ""
    @State private var expiresInDays = 7
    @State private var showInsufficientStarsAlert = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.1, green: 0.08, blue: 0.05)
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 20) {
                        // スター残高とコスト表示
                        HStack {
                            HStack(spacing: 6) {
                                Image(systemName: "star.fill")
                                    .foregroundColor(.yellow)
                                Text("\(shopManager.starBalance)")
                                    .font(.headline.weight(.bold))
                                    .foregroundColor(.yellow)
                                Text("所持")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.6))
                            }

                            Spacer()

                            HStack(spacing: 6) {
                                Text("作成コスト:")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.6))
                                Image(systemName: "star.fill")
                                    .foregroundColor(canAffordAd ? .orange : .red)
                                Text("\(AdvertisementManager.adCreationCost)")
                                    .font(.headline.weight(.bold))
                                    .foregroundColor(canAffordAd ? .orange : .red)
                            }
                        }
                        .padding()
                        .background(Color.white.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                        // タイトル
                        VStack(alignment: .leading, spacing: 8) {
                            Text("タイトル")
                                .font(.headline)
                                .foregroundColor(.white)
                            TextField("例: 新装開店セール開催中！", text: $title)
                                .textFieldStyle(.roundedBorder)
                        }
                        
                        // 内容
                        VStack(alignment: .leading, spacing: 8) {
                            Text("内容")
                                .font(.headline)
                                .foregroundColor(.white)
                            TextEditor(text: $content)
                                .frame(height: 120)
                                .padding(8)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        
                        // ビジネス名
                        VStack(alignment: .leading, spacing: 8) {
                            Text("ビジネス名")
                                .font(.headline)
                                .foregroundColor(.white)
                            TextField("例: カフェ・ド・パリ", text: $businessName)
                                .textFieldStyle(.roundedBorder)
                        }
                        
                        // カテゴリ
                        VStack(alignment: .leading, spacing: 8) {
                            Text("カテゴリ")
                                .font(.headline)
                                .foregroundColor(.white)
                            Picker("カテゴリ", selection: $selectedCategory) {
                                ForEach(AdCategory.allCases, id: \.self) { category in
                                    Label(category.rawValue, systemImage: category.icon).tag(category)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(.white)
                        }
                        
                        // 画像選択
                        VStack(alignment: .leading, spacing: 8) {
                            Text("画像（任意）")
                                .font(.headline)
                                .foregroundColor(.white)
                            Button(action: { showImagePicker = true }) {
                                HStack {
                                    if let image = selectedImage {
                                        Image(uiImage: image)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 60, height: 60)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                    } else {
                                        Image(systemName: "photo")
                                            .font(.title2)
                                            .foregroundColor(.white.opacity(0.6))
                                    }
                                    Text(selectedImage == nil ? "画像を選択" : "画像を変更")
                                        .foregroundColor(.white)
                                    Spacer()
                                }
                                .padding()
                                .background(Color.white.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                        .sheet(isPresented: $showImagePicker) {
                            ImagePicker(selectedImage: $selectedImage)
                        }
                        
                        // クーポンコード
                        VStack(alignment: .leading, spacing: 8) {
                            Text("クーポンコード（任意）")
                                .font(.headline)
                                .foregroundColor(.white)
                            TextField("例: OPEN2024", text: $couponCode)
                                .textFieldStyle(.roundedBorder)
                        }
                        
                        // 有効期限
                        VStack(alignment: .leading, spacing: 8) {
                            Text("有効期限: \(expiresInDays)日")
                                .font(.headline)
                                .foregroundColor(.white)
                            Stepper("", value: $expiresInDays, in: 1...30)
                                .labelsHidden()
                        }
                        
                        // 作成ボタン
                        Button(action: createAd) {
                            Text("広告を作成")
                                .font(.headline.weight(.bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(canCreate ? Color.orange : Color.gray)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .disabled(!canCreate)
                    }
                    .padding()
                }
            }
            .navigationTitle("広告を作成")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("閉じる") {
                        dismiss()
                    }
                    .foregroundColor(.white)
                }
            }
        }
    }
    
    private var canAffordAd: Bool {
        shopManager.canAfford(amount: AdvertisementManager.adCreationCost)
    }

    private var canCreate: Bool {
        !title.isEmpty && !content.isEmpty && !businessName.isEmpty && canAffordAd
    }
    
    private func createAd() {
        let expiresAt = Date().addingTimeInterval(TimeInterval(expiresInDays * 86400))
        let couponCodeString = couponCode.isEmpty ? nil : couponCode

        // 画像をthumbnailDataとして保存
        var thumbnailData: Data? = nil
        if let image = selectedImage {
            thumbnailData = image.jpegData(compressionQuality: 0.7)
        }

        if let _ = adManager.createAdvertisement(
            title: title,
            content: content,
            businessName: businessName,
            category: selectedCategory,
            thumbnailData: thumbnailData,
            couponCode: couponCodeString,
            expiresAt: expiresAt,
            maxRadius: 1000, // デフォルト値（配信範囲は削除されたため）
            via: multipeerManager
        ) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        }
    }
}

// MARK: - 画像ピッカー
struct ImagePicker: UIViewControllerRepresentable {
    @Binding var selectedImage: UIImage?
    @Environment(\.dismiss) var dismiss
    
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.sourceType = .photoLibrary
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ImagePicker
        
        init(_ parent: ImagePicker) {
            self.parent = parent
        }
        
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.selectedImage = image
            }
            parent.dismiss()
        }
        
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

#Preview("Ad Detail") {
    NavigationStack {
        AdvertisementDetailView(
            advertisement: Advertisement(
                id: UUID(),
                title: "新装開店セール開催中！",
                content: "駅前の新しいカフェがオープン。期間限定でコーヒー半額！",
                businessName: "カフェ・ド・パリ",
                businessPublicKey: Data(),
                category: .restaurant,
                couponCode: "OPEN2024",
                expiresAt: Date().addingTimeInterval(86400 * 7),
                createdAt: Date(),
                maxRadius: 500,
                viewCount: 42,
                boostCount: 5,
                signature: Data()
            ),
            multipeerManager: MultipeerManager()
        )
    }
}

// MARK: - カテゴリホイールビュー

struct AdCategoryWheelView: View {
    @Binding var selectedCategory: AdCategory?
    @Binding var isPresented: Bool
    @State private var rotation: Double = 0
    @State private var lastDragValue: Double = 0
    @State private var lastSwitchTime: Date = .distantPast

    private let wheelSize: CGFloat = 320
    private let innerCircleSize: CGFloat = 100
    private var filterOptions: [AdCategory?] { [nil] + AdCategory.allCases.map { $0 as AdCategory? } }
    private var currentIndex: Int {
        if let c = selectedCategory { return (AdCategory.allCases.firstIndex(of: c) ?? 0) + 1 }
        return 0
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.spring(response: 0.3)) {
                        isPresented = false
                    }
                }

            VStack {
                ZStack {
                    Circle()
                        .fill(RadialGradient(
                            colors: [Color(red: 0.12, green: 0.16, blue: 0.22), Color(red: 0.06, green: 0.08, blue: 0.12)],
                            center: .center,
                            startRadius: innerCircleSize / 2,
                            endRadius: wheelSize / 2
                        ))
                        .frame(width: wheelSize, height: wheelSize)
                        .overlay(
                            Circle()
                                .stroke(LinearGradient(
                                    colors: [Color.orange.opacity(0.3), Color.orange.opacity(0.1)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ), lineWidth: 2)
                        )

                    ForEach(Array(filterOptions.enumerated()), id: \.offset) { index, category in
                        let anglePerItem = 360.0 / Double(filterOptions.count)
                        let baseAngle = Double(index) * anglePerItem - 90.0
                        let currentAngle = baseAngle + rotation
                        let radius = (wheelSize - innerCircleSize) / 2 - 20

                        Button(action: { selectCategory(at: index) }) {
                            AdCategoryWheelIcon(
                                category: category,
                                isSelected: index == currentIndex
                            )
                        }
                        .offset(
                            x: cos(currentAngle * .pi / 180) * radius,
                            y: sin(currentAngle * .pi / 180) * radius
                        )
                    }

                    TriangleIndicator()
                        .fill(Color.orange.opacity(0.9))
                        .frame(width: 16, height: 10)
                        .offset(y: -wheelSize / 2 + 25)

                    Button(action: {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        withAnimation(.spring(response: 0.3)) {
                            isPresented = false
                        }
                    }) {
                        ZStack {
                            Circle()
                                .fill(RadialGradient(
                                    colors: [Color.orange.opacity(0.4), Color.orange.opacity(0.2)],
                                    center: .center,
                                    startRadius: 0,
                                    endRadius: 50
                                ))
                                .overlay(Circle().stroke(Color.orange.opacity(0.5), lineWidth: 2))

                            VStack(spacing: 4) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 24, weight: .bold))
                                    .foregroundColor(.white)
                                Text("決定")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.white.opacity(0.9))
                            }
                        }
                    }
                    .frame(width: innerCircleSize, height: innerCircleSize)
                }
                .frame(width: wheelSize, height: wheelSize / 2 + 30)
                .offset(y: wheelSize / 4 - 15)
                .clipped()
                .gesture(
                    DragGesture()
                        .onChanged { value in handleWheelDrag(value: value) }
                        .onEnded { _ in snapToNearestPosition() }
                )
            }
        }
        .onAppear { syncRotationToCurrentIndex() }
    }

    private func syncRotationToCurrentIndex() {
        let anglePerItem = 360.0 / Double(filterOptions.count)
        rotation = -Double(currentIndex) * anglePerItem
        lastDragValue = 0
    }

    private func selectCategory(at index: Int) {
        guard index != currentIndex else { return }
        selectedCategory = filterOptions[index]
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let anglePerItem = 360.0 / Double(filterOptions.count)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
            rotation = -Double(index) * anglePerItem
        }
        lastDragValue = 0
    }

    private func handleWheelDrag(value: DragGesture.Value) {
        // 指との追従性を向上: ドラッグ量に応じて直接回転（感度を下げる）
        let anglePerItem = 360.0 / Double(filterOptions.count)
        let currentDragValue = Double(value.translation.width) * 0.2
        let dragDelta = currentDragValue - lastDragValue
        let newRotation = rotation + dragDelta

        // 回転を適用（即座に反映）
        rotation = newRotation
        lastDragValue = currentDragValue

        // 現在のインデックスを計算
        let normalizedRotation = newRotation.truncatingRemainder(dividingBy: 360.0)
        let calculatedIndex = Int(round(-normalizedRotation / anglePerItem))
        let newIdx = ((calculatedIndex % filterOptions.count) + filterOptions.count) % filterOptions.count

        // カテゴリが変わった場合のみ更新
        if newIdx != currentIndex {
            let minInterval: TimeInterval = 0.1
            guard Date().timeIntervalSince(lastSwitchTime) > minInterval else { return }
            selectedCategory = filterOptions[newIdx]
            lastSwitchTime = Date()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func snapToNearestPosition() {
        let anglePerItem = 360.0 / Double(filterOptions.count)
        let normalizedRotation = rotation.truncatingRemainder(dividingBy: 360.0)
        let calculatedIndex = Int(round(-normalizedRotation / anglePerItem))
        let targetIndex = ((calculatedIndex % filterOptions.count) + filterOptions.count) % filterOptions.count
        let targetRotation = -Double(targetIndex) * anglePerItem

        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            rotation = targetRotation
        }
        // ドラッグ終了時にリセット
        lastDragValue = 0
    }
}

struct AdCategoryWheelIcon: View {
    let category: AdCategory?
    let isSelected: Bool
    
    private var icon: String {
        category?.icon ?? "square.grid.2x2"
    }
    
    private var title: String {
        category?.rawValue ?? "すべて"
    }
    
    private var color: Color {
        guard let category = category else { return .gray }
        switch category.color {
        case "orange": return .orange
        case "blue": return .blue
        case "green": return .green
        case "purple": return .purple
        case "brown": return .brown
        default: return .gray
        }
    }
    
    var body: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: isSelected ? 10 : 7, weight: isSelected ? .bold : .medium))
                .foregroundColor(isSelected ? .white : .white.opacity(0.3))
            ZStack {
                if isSelected {
                    Circle()
                        .fill(color.opacity(0.4))
                        .frame(width: 46, height: 46)
                        .blur(radius: 6)
                }
                Circle()
                    .fill(isSelected ? color.opacity(0.3) : Color.white.opacity(0.05))
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: isSelected ? 20 : 16))
                    .foregroundColor(isSelected ? color : .white.opacity(0.5))
            }
        }
        .scaleEffect(isSelected ? 1.15 : 0.85)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}
