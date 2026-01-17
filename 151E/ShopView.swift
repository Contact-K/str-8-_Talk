import SwiftUI

// MARK: - Shop View

struct ShopView: View {
    @ObservedObject var shopManager = ShopManager.shared
    @State private var selectedCategory: ShopItem.ShopCategory = .advertisement
    @State private var showPurchaseAlert = false
    @State private var purchaseResult: (success: Bool, message: String)?
    @State private var selectedItem: ShopItem?

    var body: some View {
        ZStack {
            // 背景
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.08, blue: 0.15),
                    Color(red: 0.02, green: 0.05, blue: 0.10)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // ヘッダー
                ShopHeader(balance: shopManager.starBalance, canClaimBonus: shopManager.canClaimDailyBonus) {
                    if shopManager.claimDailyBonus() {
                        purchaseResult = (true, "デイリーボーナス +10 スター獲得！")
                        showPurchaseAlert = true
                    }
                }

                // カテゴリタブ
                CategoryTabs(selectedCategory: $selectedCategory)

                // アイテムリスト
                ScrollView {
                    LazyVStack(spacing: 16) {
                        ForEach(filteredItems) { item in
                            ShopItemCard(
                                item: item,
                                isPurchased: shopManager.purchasedItems.contains(item.id),
                                canAfford: shopManager.canAfford(item.id)
                            ) {
                                selectedItem = item
                                showPurchaseAlert = true
                            }
                        }
                    }
                    .padding()
                }
            }
        }
        .alert(alertTitle, isPresented: $showPurchaseAlert) {
            if let item = selectedItem {
                Button("購入する") {
                    if shopManager.purchaseItem(item.id) {
                        // 特殊なアイテムの場合は追加処理
                        handleSpecialItemPurchase(item.id)
                        purchaseResult = (true, "\(item.name)を購入しました！")
                    } else {
                        purchaseResult = (false, "スターが不足しています")
                    }
                    selectedItem = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showPurchaseAlert = true
                    }
                }
                Button("キャンセル", role: .cancel) {
                    selectedItem = nil
                }
            } else {
                Button("OK") {
                    purchaseResult = nil
                }
            }
        } message: {
            Text(alertMessage)
        }
    }

    private var filteredItems: [ShopItem] {
        shopManager.shopItems.filter { $0.category == selectedCategory }
    }

    private func handleSpecialItemPurchase(_ itemId: String) {
        switch itemId {
        case "star_multiplier":
            // スター2倍を有効化
            shopManager.activateStarMultiplier()
        case "theme_ocean":
            shopManager.setTheme(.ocean)
        case "theme_sunset":
            shopManager.setTheme(.sunset)
        case "theme_sakura":
            shopManager.setTheme(.sakura)
        default:
            break
        }
    }

    private var alertTitle: String {
        if let item = selectedItem {
            return "購入確認"
        }
        if let result = purchaseResult {
            return result.success ? "成功" : "エラー"
        }
        return ""
    }

    private var alertMessage: String {
        if let item = selectedItem {
            return "\(item.name)を\(item.price)スターで購入しますか？\n\n\(item.description)"
        }
        return purchaseResult?.message ?? ""
    }
}

// MARK: - Shop Header

struct ShopHeader: View {
    let balance: Int
    let canClaimBonus: Bool
    let onClaimBonus: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("ショップ")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                HStack(spacing: 4) {
                    Image(systemName: "star.fill")
                        .foregroundColor(.yellow)
                    Text("\(balance)")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(.yellow)
                    Text("スター")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                }
            }

            Spacer()

            // デイリーボーナスボタン（Liquid Glass）
            if canClaimBonus {
                GlassCapsuleButton(
                    title: "受取",
                    icon: "gift.fill",
                    color: .orange,
                    action: onClaimBonus
                )
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("受取済")
                }
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.5))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    ZStack {
                        Capsule().fill(.ultraThinMaterial)
                        Capsule().fill(Color.white.opacity(0.05))
                        Capsule().stroke(Color.white.opacity(0.1), lineWidth: 0.5)
                    }
                )
            }
        }
        .padding()
        .background(
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(Color.white.opacity(0.03))
            }
        )
    }
}

// MARK: - Category Tabs

struct CategoryTabs: View {
    @Binding var selectedCategory: ShopItem.ShopCategory

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(ShopItem.ShopCategory.allCases, id: \.self) { category in
                    CategoryTab(
                        title: category.rawValue,
                        isSelected: selectedCategory == category
                    ) {
                        withAnimation(.spring(response: 0.3)) {
                            selectedCategory = category
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 12)
        }
    }
}

struct CategoryTab: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isSelected ? .bold : .medium))
                .foregroundColor(isSelected ? .white : .white.opacity(0.6))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    ZStack {
                        if isSelected {
                            Capsule().fill(.ultraThinMaterial)
                            Capsule().fill(Color.blue.opacity(0.4))
                            Capsule().fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.2), Color.clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                            Capsule().stroke(Color.blue.opacity(0.5), lineWidth: 1)
                        } else {
                            Capsule().fill(Color.white.opacity(0.05))
                            Capsule().stroke(Color.white.opacity(0.1), lineWidth: 0.5)
                        }
                    }
                )
        }
        .buttonStyle(PlainButtonStyle())
        .animation(.spring(response: 0.3), value: isSelected)
    }
}

// MARK: - Shop Item Card

struct ShopItemCard: View {
    let item: ShopItem
    let isPurchased: Bool
    let canAfford: Bool
    let onPurchase: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            // アイコン（Liquid Glass）
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 60, height: 60)

                Circle()
                    .fill(categoryColor.opacity(0.2))
                    .frame(width: 60, height: 60)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.15), Color.clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 60, height: 60)

                Circle()
                    .stroke(categoryColor.opacity(0.3), lineWidth: 1)
                    .frame(width: 60, height: 60)

                Image(systemName: item.icon)
                    .font(.title2)
                    .foregroundColor(categoryColor)
            }

            // 情報
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(item.name)
                        .font(.headline)
                        .foregroundColor(.white)

                    if isPurchased && !isConsumable {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundColor(.green)
                            .font(.caption)
                    }
                }

                Text(item.description)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(2)
            }

            Spacer()

            // 価格/購入ボタン（Liquid Glass）
            if isPurchased && !isConsumable {
                Text("購入済")
                    .font(.caption.bold())
                    .foregroundColor(.green)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        ZStack {
                            Capsule().fill(.ultraThinMaterial)
                            Capsule().fill(Color.green.opacity(0.2))
                            Capsule().stroke(Color.green.opacity(0.3), lineWidth: 0.5)
                        }
                    )
            } else {
                GlassCapsuleButton(
                    title: "\(item.price)",
                    icon: "star.fill",
                    color: canAfford ? .blue : .gray,
                    isEnabled: canAfford,
                    action: onPurchase
                )
            }
        }
        .padding()
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.ultraThinMaterial)

                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white.opacity(0.03))

                RoundedRectangle(cornerRadius: 16)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.08), Color.clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )

                RoundedRectangle(cornerRadius: 16)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.2), Color.white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
        )
        .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 4)
    }

    private var isConsumable: Bool {
        item.id.hasPrefix("ad_") || item.id == "super_boost" || item.id == "star_multiplier"
    }

    private var categoryColor: Color {
        switch item.category {
        case .advertisement: return .orange
        case .customization: return .purple
        case .boost: return .red
        }
    }
}

// MARK: - Star Balance Badge

struct StarBalanceBadge: View {
    @ObservedObject var shopManager = ShopManager.shared

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill")
                .foregroundColor(.yellow)
            Text("\(shopManager.starBalance)")
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(Color.yellow.opacity(0.15))
                Capsule().fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.15), Color.clear],
                        startPoint: .top,
                        endPoint: .center
                    )
                )
                Capsule().stroke(Color.yellow.opacity(0.3), lineWidth: 0.5)
            }
        )
        .shadow(color: Color.yellow.opacity(0.2), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Transaction History View

struct TransactionHistoryView: View {
    @ObservedObject var shopManager = ShopManager.shared

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.08, blue: 0.15)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // ヘッダー
                HStack {
                    Text("取引履歴")
                        .font(.title2.bold())
                        .foregroundColor(.white)

                    Spacer()

                    StarBalanceBadge()
                }
                .padding()

                if shopManager.transactions.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 50))
                            .foregroundColor(.white.opacity(0.3))
                        Text("取引履歴がありません")
                            .foregroundColor(.white.opacity(0.5))
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(shopManager.transactions, id: \.id) { transaction in
                            TransactionRow(transaction: transaction)
                                .listRowBackground(Color.white.opacity(0.05))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
        }
    }
}

struct TransactionRow: View {
    let transaction: StarTransaction

    var body: some View {
        HStack {
            // アイコン
            Image(systemName: transaction.type == "earn" ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                .foregroundColor(transaction.type == "earn" ? .green : .red)
                .font(.title2)

            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.reason)
                    .font(.subheadline)
                    .foregroundColor(.white)

                Text(transaction.timestamp, style: .relative)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.5))
            }

            Spacer()

            Text(transaction.type == "earn" ? "+\(transaction.amount)" : "\(transaction.amount)")
                .font(.headline)
                .foregroundColor(transaction.type == "earn" ? .green : .red)
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    ShopView()
}
