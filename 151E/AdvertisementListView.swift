import SwiftUI

// MARK: - 広告リストビュー（魚型切り抜きスポンサー投稿）

struct AdvertisementListView: View {
    @ObservedObject var adManager = AdvertisementManager.shared
    @StateObject private var multipeerManager = MultipeerManager()
    @State private var selectedCategory: AdCategory?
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
                        onCreateAd: { showCreateAd = true }
                    )
                    
                    // 検索バー
                    SearchBar(text: $searchText)
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    
                    // カテゴリフィルター
                    CategoryFilterBar(
                        selectedCategory: $selectedCategory,
                        adManager: adManager
                    )
                    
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

// MARK: - 検索バー

struct SearchBar: View {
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

struct AdListHeader: View {
    let todayCount: Int
    let dailyLimit: Int
    let totalAds: Int
    let onCreateAd: () -> Void
    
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

// MARK: - 魚型広告カード

struct FishAdCard: View {
    let advertisement: Advertisement
    @State private var isSwimming = false
    
    var body: some View {
        ZStack {
            // 魚型の背景
            FishCardShape()
                .fill(
                    LinearGradient(
                        colors: [categoryColor.opacity(0.4), categoryColor.opacity(0.2)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    FishCardShape()
                        .stroke(categoryColor.opacity(0.5), lineWidth: 1)
                )
            
            // コンテンツ
            HStack(spacing: 16) {
                // カテゴリアイコン
                ZStack {
                    Circle()
                        .fill(categoryColor.opacity(0.3))
                        .frame(width: 56, height: 56)
                    
                    Image(systemName: advertisement.category.icon)
                        .font(.title2)
                        .foregroundColor(categoryColor)
                }
                
                // 情報
                VStack(alignment: .leading, spacing: 6) {
                    Text(advertisement.title)
                        .font(.headline)
                        .foregroundColor(.white)
                        .lineLimit(1)
                    
                    Text(advertisement.businessName)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                    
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
                
                Spacer()
                
                // 矢印
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.3))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .frame(height: 130)
        .offset(x: isSwimming ? 3 : -3)
        .onAppear {
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                isSwimming = true
            }
        }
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

struct FishCardShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        
        // 魚の形（尻尾付き）
        path.move(to: CGPoint(x: 0, y: h * 0.5))
        
        // 上部のカーブ
        path.addQuadCurve(
            to: CGPoint(x: w * 0.85, y: h * 0.1),
            control: CGPoint(x: w * 0.3, y: 0)
        )
        
        // 尻尾（上部）
        path.addLine(to: CGPoint(x: w, y: 0))
        path.addLine(to: CGPoint(x: w * 0.9, y: h * 0.5))
        path.addLine(to: CGPoint(x: w, y: h))
        
        // 尻尾（下部）
        path.addLine(to: CGPoint(x: w * 0.85, y: h * 0.9))
        
        // 下部のカーブ
        path.addQuadCurve(
            to: CGPoint(x: 0, y: h * 0.5),
            control: CGPoint(x: w * 0.3, y: h)
        )
        
        return path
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
    @ObservedObject var multipeerManager: MultipeerManager
    @State private var showBoostConfirmation = false
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        ZStack {
            Color(red: 0.1, green: 0.08, blue: 0.05)
                .ignoresSafeArea()
            
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // ヘッダー
                    AdDetailHeader(advertisement: advertisement)
                    
                    // 画像
                    if let imageURL = advertisement.imageURL, let url = URL(string: imageURL) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .empty:
                                ProgressView()
                                    .frame(height: 200)
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(height: 200)
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                            case .failure:
                                Image(systemName: "photo")
                                    .font(.system(size: 60))
                                    .foregroundColor(.white.opacity(0.3))
                                    .frame(height: 200)
                            @unknown default:
                                EmptyView()
                            }
                        }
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
                    
                    // ブーストボタン
                    BoostButton(
                        isBoosted: advertisement.isBoosted,
                        onBoost: { showBoostConfirmation = true }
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
            Button("フレンドにシェアする") {
                if let _ = adManager.boostAdvertisement(advertisement.id, via: multipeerManager) {
                    let generator = UINotificationFeedbackGenerator()
                    generator.notificationOccurred(.success)
                }
            }
            Button("キャンセル", role: .cancel) { }
        } message: {
            Text("この広告をフレンドにシェアしますか？ブーストすると、接続中のピアに広告が配信されます。")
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
            StatItem(icon: "eye.fill", value: "\(advertisement.viewCount)", label: "閲覧", color: .blue)
            Divider().background(Color.white.opacity(0.2)).frame(height: 40)
            StatItem(icon: "arrow.up.circle.fill", value: "\(advertisement.boostCount)", label: "ブースト", color: .orange)
            Divider().background(Color.white.opacity(0.2)).frame(height: 40)
            StatItem(icon: "clock", value: advertisement.timeRemaining, label: "残り時間", color: .green)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.1))
        )
        .padding(.horizontal)
    }
}

struct StatItem: View {
    let icon: String
    let value: String
    let label: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(color)
            Text(value)
                .font(.headline)
                .foregroundColor(.white)
            Text(label)
                .font(.caption2)
                .foregroundColor(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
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
    AdvertisementListView()
}

// MARK: - 広告作成ビュー

struct CreateAdvertisementView: View {
    @ObservedObject var multipeerManager: MultipeerManager
    @ObservedObject var adManager = AdvertisementManager.shared
    @Environment(\.dismiss) var dismiss
    
    @State private var title = ""
    @State private var content = ""
    @State private var businessName = ""
    @State private var selectedCategory: AdCategory = .restaurant
    @State private var imageURL = ""
    @State private var couponCode = ""
    @State private var expiresInDays = 7
    @State private var maxRadius: Double = 500
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.1, green: 0.08, blue: 0.05)
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 20) {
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
                        
                        // 画像URL
                        VStack(alignment: .leading, spacing: 8) {
                            Text("画像URL（任意）")
                                .font(.headline)
                                .foregroundColor(.white)
                            TextField("https://...", text: $imageURL)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.URL)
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
                        
                        // 配信範囲
                        VStack(alignment: .leading, spacing: 8) {
                            Text("配信範囲: \(Int(maxRadius))m")
                                .font(.headline)
                                .foregroundColor(.white)
                            Slider(value: $maxRadius, in: 100...5000, step: 100)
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
    
    private var canCreate: Bool {
        !title.isEmpty && !content.isEmpty && !businessName.isEmpty
    }
    
    private func createAd() {
        let expiresAt = Date().addingTimeInterval(TimeInterval(expiresInDays * 86400))
        let imageURLString = imageURL.isEmpty ? nil : imageURL
        let couponCodeString = couponCode.isEmpty ? nil : couponCode
        
        if let _ = adManager.createAdvertisement(
            title: title,
            content: content,
            businessName: businessName,
            category: selectedCategory,
            imageURL: imageURLString,
            couponCode: couponCodeString,
            expiresAt: expiresAt,
            maxRadius: maxRadius,
            via: multipeerManager
        ) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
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
