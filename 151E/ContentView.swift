import SwiftUI
import MultipeerConnectivity

struct ContentView: View {
    @StateObject private var multipeerManager = MultipeerManager()
    @StateObject private var friendManager = FriendManager.shared
    @StateObject private var adManager = AdvertisementManager.shared
    @State private var isConnected = false
    @State private var selectedTab: MainTab = .threads
    @State private var filterCategory: ThreadCategory? = nil
    @State private var isFilterMode = false
    @State private var showCreateThread = false
    @State private var isPreviewShowing = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                TabContentView(
                    selectedTab: selectedTab,
                    multipeerManager: multipeerManager,
                    isConnected: $isConnected,
                    filterCategory: $filterCategory,
                    isFilterMode: $isFilterMode,
                    showCreateThread: $showCreateThread,
                    isPreviewShowing: $isPreviewShowing
                )
                
                // 受信呼び出しオーバーレイ
                IncomingCallsOverlay()
                
                // プレビュー表示中はホイールを無効化
                if !isPreviewShowing {
                    VStack {
                        Spacer()
                            .contentShape(Rectangle())
                            .allowsHitTesting(false)
                        
                        if isFilterMode {
                            FilterWheelNavigation(
                                filterCategory: $filterCategory,
                                isFilterMode: $isFilterMode
                            )
                        } else {
                            ClickWheelNavigation(
                                selectedTab: $selectedTab,
                                isConnected: $isConnected,
                                multipeerManager: multipeerManager
                            )
                        }
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
                
                if showCreateThread {
                    CreateThreadOverlay(
                        isShowing: $showCreateThread,
                        multipeerManager: multipeerManager
                    )
                }
            }
        }
        .task {
            PermissionManager.shared.requestRequiredPermissions()
            try? await Task.sleep(for: .seconds(0.5))
            multipeerManager.startAdvertising()
            multipeerManager.startBrowsing()
            isConnected = true
            // サンプルスレッドなし
        }
        .onChange(of: multipeerManager.connectedPeers) { oldValue, peers in
            let nearbyNames = peers.map { $0.displayName }
            friendManager.updateNearbyStatus(nearbyDevices: nearbyNames)
            for peer in peers { friendManager.updateLastSeen(deviceName: peer.displayName) }
        }
    }
}

struct CreateThreadOverlay: View {
    @Binding var isShowing: Bool
    @ObservedObject var multipeerManager: MultipeerManager
    @State private var threadTitle = ""
    @State private var selectedCategory: ThreadCategory = .hotNow
    @State private var showCategoryPicker = false
    @FocusState private var isTitleFocused: Bool
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.8).ignoresSafeArea().onTapGesture { isTitleFocused = false }
            VStack(spacing: 0) {
                HStack {
                    Button(action: { withAnimation(.spring(response: 0.3)) { isShowing = false } }) {
                        Image(systemName: "xmark").font(.title3.weight(.semibold)).foregroundColor(.white.opacity(0.7)).frame(width: 36, height: 36).background(Color.white.opacity(0.1)).clipShape(Circle())
                    }
                    Spacer()
                    Text("スレッドを立てる").font(.headline.weight(.bold)).foregroundColor(.white)
                    Spacer()
                    Button(action: createThread) {
                        Text("投稿").font(.subheadline.weight(.bold)).foregroundColor(threadTitle.isEmpty ? .white.opacity(0.3) : .white).padding(.horizontal, 16).padding(.vertical, 8).background(Capsule().fill(threadTitle.isEmpty ? Color.white.opacity(0.1) : selectedCategory.swiftUIColor))
                    }.disabled(threadTitle.isEmpty)
                }.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 16)
                
                Button(action: { withAnimation(.spring(response: 0.3)) { showCategoryPicker.toggle() } }) {
                    HStack(spacing: 12) {
                        Text(selectedCategory.emoji).font(.title)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selectedCategory.shortName).font(.headline.weight(.bold)).foregroundColor(.white)
                            Text("カテゴリを選択").font(.caption).foregroundColor(.white.opacity(0.5))
                        }
                        Spacer()
                        Image(systemName: showCategoryPicker ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold)).foregroundColor(.white.opacity(0.5))
                    }.padding(16).background(RoundedRectangle(cornerRadius: 16).fill(selectedCategory.swiftUIColor.opacity(0.2)).overlay(RoundedRectangle(cornerRadius: 16).stroke(selectedCategory.swiftUIColor.opacity(0.5), lineWidth: 1)))
                }.padding(.horizontal, 20)
                
                if showCategoryPicker {
                    CategoryPickerGrid(selectedCategory: $selectedCategory, showPicker: $showCategoryPicker).padding(.horizontal, 20).padding(.top, 12).transition(.opacity.combined(with: .move(edge: .top)))
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("タイトル").font(.subheadline.weight(.semibold)).foregroundColor(.white.opacity(0.6))
                    TextField("何について話す？", text: $threadTitle).font(.title3).foregroundColor(.white).focused($isTitleFocused).padding(16).background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.08)).overlay(RoundedRectangle(cornerRadius: 16).stroke(isTitleFocused ? selectedCategory.swiftUIColor : Color.white.opacity(0.1), lineWidth: 1)))
                    Text("\(threadTitle.count)/50").font(.caption).foregroundColor(threadTitle.count > 50 ? .red : .white.opacity(0.4)).frame(maxWidth: .infinity, alignment: .trailing)
                }.padding(.horizontal, 20).padding(.top, 20)
                
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill").font(.title3).foregroundColor(.yellow.opacity(0.8))
                    Text("スレッドは1時間後に自動的に消えます").font(.caption).foregroundColor(.white.opacity(0.5))
                }.padding(.bottom, 200)
            }.background(RoundedRectangle(cornerRadius: 32).fill(.ultraThinMaterial).ignoresSafeArea())
        }.onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { isTitleFocused = true } }
    }
    
    private func createThread() {
        guard !threadTitle.isEmpty else { return }
        // Multipeer経由で生成し、参加者とP2P同期を正しく初期化
        multipeerManager.createThread(title: String(threadTitle.prefix(50)), category: selectedCategory)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.spring(response: 0.3)) { isShowing = false }
    }
}

struct CategoryPickerGrid: View {
    @Binding var selectedCategory: ThreadCategory
    @Binding var showPicker: Bool
    let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
    
    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(ThreadCategory.allCases, id: \.self) { category in
                Button(action: {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    selectedCategory = category
                    withAnimation(.spring(response: 0.3)) { showPicker = false }
                }) {
                    VStack(spacing: 6) {
                        Text(category.emoji).font(.title2)
                        Text(category.shortName).font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.8))
                    }.frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(selectedCategory == category ? category.swiftUIColor.opacity(0.4) : Color.white.opacity(0.05)).overlay(RoundedRectangle(cornerRadius: 12).stroke(selectedCategory == category ? category.swiftUIColor : Color.clear, lineWidth: 2)))
                }
            }
        }
    }
}

enum MainTab: String, CaseIterable {
    case threads = "ホーム", friends = "フレンド", ads = "広告", settings = "設定"
    var iconName: String {
        switch self { case .threads: return "fish.fill"; case .friends: return "person.2.fill"; case .ads: return "megaphone.fill"; case .settings: return "gearshape.fill" }
    }
    var title: String { rawValue }
    var highlightColor: Color {
        switch self { case .threads: return .cyan; case .friends: return .green; case .ads: return .orange; case .settings: return .gray }
    }
}

struct TabContentView: View {
    let selectedTab: MainTab
    @ObservedObject var multipeerManager: MultipeerManager
    @Binding var isConnected: Bool
    @Binding var filterCategory: ThreadCategory?
    @Binding var isFilterMode: Bool
    @Binding var showCreateThread: Bool
    @Binding var isPreviewShowing: Bool
    
    var body: some View {
        switch selectedTab {
        case .threads: ThreadListView(multipeerManager: multipeerManager, filterCategory: $filterCategory, isFilterMode: $isFilterMode, showCreateThread: $showCreateThread, isPreviewShowing: $isPreviewShowing)
        case .friends: FriendListView(multipeerManager: multipeerManager)
        case .ads: AdvertisementListView()
        case .settings: SettingsView(multipeerManager: multipeerManager, isConnected: $isConnected)
        }
    }
}

struct FilterWheelNavigation: View {
    @Binding var filterCategory: ThreadCategory?
    @Binding var isFilterMode: Bool
    @State private var rotation: Double = 0
    @State private var lastSwitchTime: Date = .distantPast
    private let wheelSize: CGFloat = 320
    private let innerCircleSize: CGFloat = 100
    private var filterOptions: [ThreadCategory?] { [nil] + ThreadCategory.allCases.map { $0 as ThreadCategory? } }
    private var currentIndex: Int {
        if let c = filterCategory { return (ThreadCategory.allCases.firstIndex(of: c) ?? 0) + 1 }
        return 0
    }
    
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(red: 0.12, green: 0.16, blue: 0.22), Color(red: 0.06, green: 0.08, blue: 0.12)], center: .center, startRadius: innerCircleSize / 2, endRadius: wheelSize / 2)).frame(width: wheelSize, height: wheelSize).overlay(Circle().stroke(LinearGradient(colors: [Color.cyan.opacity(0.3), Color.cyan.opacity(0.1)], startPoint: .top, endPoint: .bottom), lineWidth: 2))
            ForEach(Array(filterOptions.enumerated()), id: \.offset) { index, category in
                let anglePerItem = 360.0 / Double(filterOptions.count)
                let baseAngle = Double(index) * anglePerItem - 90.0
                let currentAngle = baseAngle + rotation
                let radius = (wheelSize - innerCircleSize) / 2 - 20
                FilterOptionIcon(category: category, isSelected: index == currentIndex).offset(x: cos(currentAngle * .pi / 180) * radius, y: sin(currentAngle * .pi / 180) * radius)
            }
            TriangleIndicator().fill(Color.cyan.opacity(0.9)).frame(width: 16, height: 10).offset(y: -wheelSize / 2 + 25)
            Button(action: { UIImpactFeedbackGenerator(style: .medium).impactOccurred(); withAnimation(.spring(response: 0.3)) { isFilterMode = false } }) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [Color.cyan.opacity(0.4), Color.cyan.opacity(0.2)], center: .center, startRadius: 0, endRadius: 50)).overlay(Circle().stroke(Color.cyan.opacity(0.5), lineWidth: 2))
                    VStack(spacing: 4) { Image(systemName: "checkmark").font(.system(size: 24, weight: .bold)).foregroundColor(.white); Text("決定").font(.system(size: 11, weight: .bold)).foregroundColor(.white.opacity(0.9)) }
                }
            }.frame(width: innerCircleSize, height: innerCircleSize)
        }.frame(width: wheelSize, height: wheelSize / 2 + 30).offset(y: wheelSize / 4 - 15).clipped().gesture(DragGesture().onChanged { v in handleWheelDrag(value: v) })
    }
    
    private func handleWheelDrag(value: DragGesture.Value) {
        guard Date().timeIntervalSince(lastSwitchTime) > 0.25 else { return }
        if abs(value.translation.width) > 30 {
            let dir = value.translation.width > 0 ? -1 : 1
            let newIdx = (currentIndex + dir + filterOptions.count) % filterOptions.count
            let anglePerItem = 360.0 / Double(filterOptions.count)
            withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { rotation = -Double(newIdx) * anglePerItem; filterCategory = filterOptions[newIdx] }
            lastSwitchTime = Date(); UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

struct FilterOptionIcon: View {
    let category: ThreadCategory?
    let isSelected: Bool
    private var emoji: String { category?.emoji ?? "🐟" }
    private var title: String { category?.shortName ?? "すべて" }
    private var color: Color { category?.swiftUIColor ?? .cyan }
    
    var body: some View {
        VStack(spacing: 2) {
            Text(title).font(.system(size: isSelected ? 10 : 7, weight: isSelected ? .bold : .medium)).foregroundColor(isSelected ? .white : .white.opacity(0.3))
            ZStack {
                if isSelected { Circle().fill(color.opacity(0.4)).frame(width: 46, height: 46).blur(radius: 6) }
                Circle().fill(isSelected ? color.opacity(0.3) : Color.white.opacity(0.05)).frame(width: 38, height: 38)
                Text(emoji).font(.system(size: isSelected ? 20 : 16))
            }
        }.scaleEffect(isSelected ? 1.15 : 0.85).animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

struct ClickWheelNavigation: View {
    @Binding var selectedTab: MainTab
    @Binding var isConnected: Bool
    @ObservedObject var multipeerManager: MultipeerManager
    @State private var rotation: Double = 0
    @State private var isLongPressing = false
    @State private var longPressProgress: CGFloat = 0
    @State private var showToggleRipple = false
    @State private var lastSwitchTime: Date = .distantPast
    private let wheelSize: CGFloat = 320
    private let innerCircleSize: CGFloat = 100
    private var currentTabIndex: Int { MainTab.allCases.firstIndex(of: selectedTab) ?? 0 }
    
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(red: 0.16, green: 0.16, blue: 0.20), Color(red: 0.08, green: 0.08, blue: 0.10)], center: .center, startRadius: innerCircleSize / 2, endRadius: wheelSize / 2)).frame(width: wheelSize, height: wheelSize).overlay(Circle().stroke(LinearGradient(colors: [Color.white.opacity(0.15), Color.white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 2))
            ForEach(Array(MainTab.allCases.enumerated()), id: \.element) { index, tab in
                let baseAngle = Double(index) * 90.0 - 90.0
                let currentAngle = baseAngle + rotation
                let radius = (wheelSize - innerCircleSize) / 2 - 20
                WheelTabIcon(tab: tab, isSelected: tab == selectedTab).offset(x: cos(currentAngle * .pi / 180) * radius, y: sin(currentAngle * .pi / 180) * radius)
            }
            TriangleIndicator().fill(Color.white.opacity(0.9)).frame(width: 16, height: 10).offset(y: -wheelSize / 2 + 25)
            CenterStatusButton(isConnected: $isConnected, isLongPressing: $isLongPressing, longPressProgress: $longPressProgress, showRipple: $showToggleRipple, peerCount: multipeerManager.connectedPeers.count, multipeerManager: multipeerManager).frame(width: innerCircleSize, height: innerCircleSize)
        }.frame(width: wheelSize, height: wheelSize / 2 + 30).offset(y: wheelSize / 4 - 15).clipped().gesture(DragGesture().onChanged { v in handleWheelDrag(value: v) })
    }
    
    private func handleWheelDrag(value: DragGesture.Value) {
        guard Date().timeIntervalSince(lastSwitchTime) > 0.35 else { return }
        if abs(value.translation.width) > 40 {
            let dir = value.translation.width > 0 ? -1 : 1
            let newIdx = (currentTabIndex + dir + MainTab.allCases.count) % MainTab.allCases.count
            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { rotation = -Double(newIdx) * 90.0; selectedTab = MainTab.allCases[newIdx] }
            lastSwitchTime = Date(); UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }
}

struct TriangleIndicator: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

struct WheelTabIcon: View {
    let tab: MainTab
    let isSelected: Bool
    
    var body: some View {
        VStack(spacing: 2) {
            Text(tab.title).font(.system(size: isSelected ? 11 : 8, weight: isSelected ? .bold : .medium)).foregroundColor(isSelected ? .white : .white.opacity(0.25))
            ZStack {
                if isSelected { Circle().fill(tab.highlightColor.opacity(0.3)).frame(width: 50, height: 50).blur(radius: 8) }
                Circle().fill(isSelected ? tab.highlightColor.opacity(0.2) : Color.white.opacity(0.05)).frame(width: 42, height: 42)
                Image(systemName: tab.iconName).font(.system(size: isSelected ? 20 : 16, weight: isSelected ? .bold : .medium)).foregroundColor(isSelected ? tab.highlightColor : .white.opacity(0.35))
            }
        }.scaleEffect(isSelected ? 1.1 : 0.9).animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

struct CenterStatusButton: View {
    @Binding var isConnected: Bool
    @Binding var isLongPressing: Bool
    @Binding var longPressProgress: CGFloat
    @Binding var showRipple: Bool
    let peerCount: Int
    @ObservedObject var multipeerManager: MultipeerManager
    
    private var statusColor: Color {
        if !isConnected { return .gray }
        else if peerCount > 0 { return .green }
        else { return .orange }
    }
    private var statusText: String {
        if !isConnected { return "OFF" }
        else if peerCount > 0 { return "\(peerCount)人" }
        else { return "検索中" }
    }
    
    var body: some View {
        ZStack {
            if showRipple { Circle().stroke(statusColor, lineWidth: 3).scaleEffect(showRipple ? 1.6 : 1.0).opacity(showRipple ? 0 : 1).animation(.easeOut(duration: 0.6), value: showRipple) }
            if isLongPressing { Circle().stroke(Color.white.opacity(0.12), lineWidth: 6); Circle().trim(from: 0, to: longPressProgress).stroke(isConnected ? Color.red : Color.green, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90)) }
            Circle().fill(RadialGradient(colors: [Color(red: 0.22, green: 0.22, blue: 0.26), Color(red: 0.12, green: 0.12, blue: 0.15)], center: .center, startRadius: 0, endRadius: 50)).overlay(Circle().stroke(Color.white.opacity(0.08), lineWidth: 1)).scaleEffect(isLongPressing ? 0.9 : 1.0).animation(.spring(response: 0.2), value: isLongPressing)
            VStack(spacing: 6) { Circle().fill(statusColor).frame(width: 16, height: 16).shadow(color: statusColor.opacity(0.8), radius: 6); Text(statusText).font(.system(size: 12, weight: .bold)).foregroundColor(.white.opacity(0.9)) }
        }.onLongPressGesture(minimumDuration: 0.6, pressing: { p in if p { startLongPress() } else { cancelLongPress() } }) { completeLongPress() }
    }
    
    private func startLongPress() { isLongPressing = true; withAnimation(.linear(duration: 0.6)) { longPressProgress = 1.0 }; UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    private func cancelLongPress() { isLongPressing = false; withAnimation(.easeOut(duration: 0.2)) { longPressProgress = 0 } }
    private func completeLongPress() {
        isLongPressing = false; longPressProgress = 0
        withAnimation(.spring(response: 0.3)) { isConnected.toggle(); showRipple = true }
        if isConnected { multipeerManager.startAdvertising(); multipeerManager.startBrowsing() } else { multipeerManager.stopAll() }
        UINotificationFeedbackGenerator().notificationOccurred(isConnected ? .success : .warning)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showRipple = false }
    }
}

struct SettingsView: View {
    @ObservedObject var multipeerManager: MultipeerManager
    @Binding var isConnected: Bool
    @ObservedObject var friendManager = FriendManager.shared
    @ObservedObject var adManager = AdvertisementManager.shared
    @State private var showSavedThreads = false
    @State private var savedThreads: [Thread] = []
    
    var body: some View {
        ZStack {
            // 背景グラデーション
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.10, blue: 0.20),
                    Color(red: 0.05, green: 0.08, blue: 0.18)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 24) {
                    // ヘッダー
                    SettingsHeader()
                    
                    // 接続状態カード
                    SettingsCard {
                        VStack(spacing: 16) {
                            HStack {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                                    .font(.title2)
                                    .foregroundColor(.cyan)
                                Text("接続状態")
                                    .font(.headline.weight(.bold))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("接続中のピア")
                                        .font(.subheadline)
                                        .foregroundColor(.white.opacity(0.7))
                                    Text("\(multipeerManager.connectedPeers.count)人")
                                        .font(.title2.weight(.bold))
                                        .foregroundColor(multipeerManager.connectedPeers.isEmpty ? .orange : .green)
                                }
                                
                                Spacer()
                                
                                Toggle("", isOn: $isConnected)
                                    .labelsHidden()
                                    .tint(.cyan)
                                    .onChange(of: isConnected) { _, newValue in
                                        if newValue {
                                            multipeerManager.startAdvertising()
                                            multipeerManager.startBrowsing()
                                        } else {
                                            multipeerManager.stopAll()
                                        }
                                    }
                            }
                        }
                    }
                    
                    // 保存スレッドカード
                    SettingsCard {
                        VStack(spacing: 16) {
                            HStack {
                                Image(systemName: "archivebox.fill")
                                    .font(.title2)
                                    .foregroundColor(.purple)
                                Text("保存スレッド")
                                    .font(.headline.weight(.bold))
                                    .foregroundColor(.white)
                                Spacer()
                                Button(action: {
                                    loadSavedThreads()
                                    showSavedThreads = true
                                }) {
                                    HStack(spacing: 4) {
                                        Text("閲覧")
                                            .font(.caption.weight(.semibold))
                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                    }
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.purple.opacity(0.3))
                                    .clipShape(Capsule())
                                }
                            }
                            
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("保存済み")
                                        .font(.subheadline)
                                        .foregroundColor(.white.opacity(0.7))
                                    Text("\(savedThreads.count)件")
                                        .font(.title2.weight(.bold))
                                        .foregroundColor(.purple)
                                }
                                
                                Spacer()
                                
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text("アクティブ")
                                        .font(.subheadline)
                                        .foregroundColor(.white.opacity(0.7))
                                    Text("\(multipeerManager.threads.count)件")
                                        .font(.title2.weight(.bold))
                                        .foregroundColor(.cyan)
                                }
                            }
                        }
                    }
                    
                    // フレンド統計カード
                    SettingsCard {
                        VStack(spacing: 16) {
                            HStack {
                                Image(systemName: "person.2.fill")
                                    .font(.title2)
                                    .foregroundColor(.blue)
                                Text("フレンド")
                                    .font(.headline.weight(.bold))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            
                            HStack(spacing: 20) {
                                StatItem(
                                    icon: "person.2.fill",
                                    label: "総数",
                                    value: "\(friendManager.totalFriends)",
                                    color: .blue
                                )
                                
                                StatItem(
                                    icon: "location.fill",
                                    label: "近く",
                                    value: "\(friendManager.nearbyFriends)",
                                    color: .green
                                )
                                
                                StatItem(
                                    icon: "checkmark.shield.fill",
                                    label: "信頼",
                                    value: "\(friendManager.trustedFriends)",
                                    color: .green
                                )
                            }
                        }
                    }
                    
                    // 広告統計カード
                    SettingsCard {
                        VStack(spacing: 16) {
                            HStack {
                                Image(systemName: "megaphone.fill")
                                    .font(.title2)
                                    .foregroundColor(.orange)
                                Text("広告")
                                    .font(.headline.weight(.bold))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            
                            HStack(spacing: 20) {
                                StatItem(
                                    icon: "megaphone.fill",
                                    label: "受信済み",
                                    value: "\(adManager.advertisements.count)",
                                    color: .orange
                                )
                                
                                StatItem(
                                    icon: "eye.fill",
                                    label: "今日",
                                    value: "\(adManager.todayViewCount)/\(adManager.dailyAdLimit)",
                                    color: .yellow
                                )
                            }
                        }
                    }
                    
                    // アクションカード
                    SettingsCard {
                        VStack(spacing: 12) {
                            Button(action: {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }) {
                                HStack {
                                    Image(systemName: "gear")
                                        .font(.title3)
                                    Text("設定アプリを開く")
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.caption)
                                }
                                .foregroundColor(.white)
                                .padding()
                                .background(Color.white.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle("設定")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            loadSavedThreads()
        }
        .sheet(isPresented: $showSavedThreads) {
            SavedThreadsView(threads: savedThreads, multipeerManager: multipeerManager)
        }
    }
    
    private func loadSavedThreads() {
        savedThreads = StorageManager.shared.fetchAllThreads()
    }
}

// MARK: - 設定カード

struct SettingsCard<Content: View>: View {
    let content: Content
    
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    
    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(Color.white.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                )
        )
    }
}

// MARK: - 統計アイテム

struct StatItem: View {
    let icon: String
    let label: String
    let value: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(color)
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundColor(.white)
            Text(label)
                .font(.caption2)
                .foregroundColor(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 設定ヘッダー

struct SettingsHeader: View {
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("設定")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text("アプリの設定と情報")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.7))
            }
            Spacer()
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - 保存スレッドビュー

struct SavedThreadsView: View {
    let threads: [Thread]
    @ObservedObject var multipeerManager: MultipeerManager
    @Environment(\.dismiss) var dismiss
    @State private var selectedThread: Thread?
    
    var body: some View {
        NavigationStack {
            ZStack {
                // 背景
                LinearGradient(
                    colors: [
                        Color(red: 0.08, green: 0.10, blue: 0.20),
                        Color(red: 0.05, green: 0.08, blue: 0.18)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                
                if threads.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "archivebox")
                            .font(.system(size: 60))
                            .foregroundColor(.white.opacity(0.3))
                        Text("保存されたスレッドがありません")
                            .font(.headline)
                            .foregroundColor(.white.opacity(0.7))
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(threads) { thread in
                                SavedThreadCard(thread: thread) {
                                    selectedThread = thread
                                }
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("保存スレッド")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("閉じる") {
                        dismiss()
                    }
                    .foregroundColor(.white)
                }
            }
            .navigationDestination(item: $selectedThread) { thread in
                ThreadDetailView(multipeerManager: multipeerManager, thread: thread)
            }
        }
    }
}

// MARK: - 保存スレッドカード

struct SavedThreadCard: View {
    let thread: Thread
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 16) {
                // カテゴリアイコン
                ZStack {
                    Circle()
                        .fill(thread.category.swiftUIColor.opacity(0.2))
                        .frame(width: 50, height: 50)
                    
                    Text(thread.category.emoji)
                        .font(.title2)
                }
                
                // 情報
                VStack(alignment: .leading, spacing: 6) {
                    Text(thread.title)
                        .font(.headline.weight(.semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    
                    HStack(spacing: 12) {
                        Label("\(thread.messageCount)件", systemImage: "bubble.left.fill")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.7))
                        
                        Label(thread.lastUpdate, style: .relative)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.7))
                    }
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.4))
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(thread.category.swiftUIColor.opacity(0.3), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}

struct SecureScreenModifier: ViewModifier {
    @State private var isCaptured = false
    func body(content: Content) -> some View {
        ZStack {
            content
                .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
                    isCaptured = UIScreen.main.isCaptured
                }
            if isCaptured {
                Color.black.opacity(0.98)
                    .ignoresSafeArea()
                VStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 48))
                        .foregroundColor(.yellow)
                    Text("スクリーンショット・録画は禁止されています")
                        .font(.title2.bold())
                        .foregroundColor(.white)
                        .padding()
                    Text("匿名性保護のため、画面キャプチャはできません")
                        .font(.body)
                        .foregroundColor(.white.opacity(0.8))
                }
            }
        }
    }
}

#Preview { ContentView() }
