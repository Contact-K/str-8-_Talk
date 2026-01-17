import SwiftUI

import SwiftUI

struct ThreadListView: View {
    @ObservedObject var multipeerManager: MultipeerManager
    @Binding var filterCategory: ThreadCategory?
    @Binding var isFilterMode: Bool
    @Binding var showCreateThread: Bool
    @Binding var isPreviewShowing: Bool
    @State private var selectedThread: Thread?
    @State private var showPreview = false
    @State private var navigateToThread = false
    
    private var filteredThreads: [Thread] {
        if let category = filterCategory {
            return multipeerManager.threads.filter { $0.category == category }
        }
        return multipeerManager.threads
    }
    
    var body: some View {
        ZStack {
            AquariumBackground()
                .ignoresSafeArea()
            
            FishTankView(
                threads: filteredThreads,
                onFishTapped: { thread in
                    print("🎯 魚タップ: \(thread.title)")
                    selectedThread = thread
                    withAnimation(.spring(response: 0.3)) {
                        showPreview = true
                        isPreviewShowing = true
                    }
                }
            )
            
            VStack {
                AquariumHeaderView(
                    threadCount: filteredThreads.count,
                    onlineFriends: FriendManager.shared.nearbyFriends,
                    filterCategory: $filterCategory,
                    isFilterMode: $isFilterMode,
                    showCreateThread: $showCreateThread
                )
                Spacer()
            }
            
            if showPreview, let thread = selectedThread {
                FishPreviewOverlay(
                    thread: thread,
                    isShowing: $showPreview,
                    onJoin: {
                        showPreview = false
                        isPreviewShowing = false
                        navigateToThread = true
                    },
                    onDismiss: {
                        isPreviewShowing = false
                    }
                )
                .transition(.opacity)
            }
        }
        // 修正箇所: isReadOnly引数を明示的に追加
        .navigationDestination(isPresented: $navigateToThread) {
            if let thread = selectedThread {
                ThreadDetailView(
                    multipeerManager: multipeerManager,
                    thread: thread,
                    isReadOnly: false
                )
            }
        }
    }
}

// MARK: - 水槽背景

struct AquariumBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.20, blue: 0.40),
                    Color(red: 0.02, green: 0.25, blue: 0.50),
                    Color(red: 0.03, green: 0.20, blue: 0.45),
                    Color(red: 0.05, green: 0.15, blue: 0.35)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            LightRaysView()
        }
    }
}

// MARK: - 光の揺らぎ

struct LightRaysView: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate
                for i in 0..<6 {
                    let baseX = CGFloat(i) * size.width / 5
                    let x = baseX + sin(time * 0.5 + Double(i) * 0.8) * 25
                    
                    var path = Path()
                    path.move(to: CGPoint(x: x - 10, y: 0))
                    path.addLine(to: CGPoint(x: x + 80, y: size.height))
                    path.addLine(to: CGPoint(x: x - 80, y: size.height))
                    path.closeSubpath()
                    
                    context.fill(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [.white.opacity(0.06), .white.opacity(0.01)]),
                            startPoint: CGPoint(x: x, y: 0),
                            endPoint: CGPoint(x: x, y: size.height)
                        )
                    )
                }
            }
        }
    }
}

// MARK: - 魚の水槽ビュー

struct FishTankView: View {
    let threads: [Thread]
    let onFishTapped: (Thread) -> Void
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(threads) { thread in
                    SwimmingFishView(
                        thread: thread,
                        bounds: geometry.size,
                        onTap: { onFishTapped(thread) }
                    )
                }
                
                // 泡
                BubblesView(bounds: geometry.size)
            }
        }
    }
}

// MARK: - 泳ぐ魚

struct SwimmingFishView: View {
    let thread: Thread
    let bounds: CGSize
    let onTap: () -> Void
    
    @State private var position: CGPoint = .zero
    @State private var facingRight = true
    @State private var hasInitialized = false
    
    private var fishSize: CGFloat {
        let count = thread.messageCount
        switch count {
        case 0...3: return 60
        case 4...6: return 75
        default: return 90
        }
    }
    
    private var swimSpeed: Double {
        if let latest = thread.latestMessage {
            let timeSince = Date().timeIntervalSince(latest.timestamp)
            if timeSince < 60 { return 4 }
            else if timeSince < 300 { return 6 }
        }
        return 10
    }
    
    var body: some View {
        ZStack {
            // 影
            FishShape()
                .fill(Color.black.opacity(0.2))
                .frame(width: fishSize, height: fishSize * 0.6)
                .scaleEffect(x: facingRight ? 1 : -1, y: 1)
                .offset(x: 3, y: 3)
                .blur(radius: 2)
                .position(position)
            
            // 魚本体
            FishShape()
                .fill(thread.category.swiftUIColor)
                .frame(width: fishSize, height: fishSize * 0.6)
                .scaleEffect(x: facingRight ? 1 : -1, y: 1)
                .position(position)
            
            // タップ領域（大きめの透明円）
            Circle()
                .fill(Color.white.opacity(0.001))
                .frame(width: fishSize * 3, height: fishSize * 3)
                .contentShape(Circle())
                .position(position)
                .onTapGesture {
                    print("🐟 タップ検出: \(thread.title)")
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onTap()
                }
        }
        .opacity(hasInitialized ? 1 : 0)
        .onAppear {
            initializeFish()
        }
    }
    
    private func initializeFish() {
        let safeWidth = max(100, bounds.width - 100)
        let safeHeight = max(200, bounds.height - 300)
        position = CGPoint(
            x: CGFloat.random(in: 80...safeWidth),
            y: CGFloat.random(in: 100...safeHeight)
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.easeIn(duration: 0.3)) {
                hasInitialized = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                swim()
            }
        }
    }
    
    private func swim() {
        guard hasInitialized else { return }
        let safeWidth = max(100, bounds.width - 100)
        let safeHeight = max(200, bounds.height - 300)
        let targetX = CGFloat.random(in: 80...safeWidth)
        let targetY = CGFloat.random(in: 100...safeHeight)
        
        facingRight = targetX > position.x
        
        withAnimation(.easeInOut(duration: swimSpeed)) {
            position = CGPoint(x: targetX, y: targetY)
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + swimSpeed + Double.random(in: 0.5...2)) {
            swim()
        }
    }
}

// MARK: - 魚の形

struct FishShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        
        // 体
        path.move(to: CGPoint(x: 0, y: h / 2))
        path.addQuadCurve(
            to: CGPoint(x: w * 0.7, y: 0),
            control: CGPoint(x: w * 0.2, y: 0)
        )
        path.addQuadCurve(
            to: CGPoint(x: w * 0.85, y: h / 2),
            control: CGPoint(x: w, y: h * 0.2)
        )
        path.addQuadCurve(
            to: CGPoint(x: w * 0.7, y: h),
            control: CGPoint(x: w, y: h * 0.8)
        )
        path.addQuadCurve(
            to: CGPoint(x: 0, y: h / 2),
            control: CGPoint(x: w * 0.2, y: h)
        )
        
        // 尾びれ
        path.move(to: CGPoint(x: 0, y: h / 2))
        path.addLine(to: CGPoint(x: -w * 0.2, y: h * 0.2))
        path.addLine(to: CGPoint(x: -w * 0.1, y: h / 2))
        path.addLine(to: CGPoint(x: -w * 0.2, y: h * 0.8))
        path.closeSubpath()
        
        return path
    }
}

// MARK: - 泡

struct BubblesView: View {
    let bounds: CGSize
    @State private var bubbles: [Bubble] = []
    
    struct Bubble: Identifiable {
        let id = UUID()
        var x: CGFloat
        var y: CGFloat
        var size: CGFloat
        var speed: Double
    }
    
    var body: some View {
        ZStack {
            ForEach(bubbles) { bubble in
                Circle()
                    .fill(Color.white.opacity(0.2))
                    .frame(width: bubble.size, height: bubble.size)
                    .position(x: bubble.x, y: bubble.y)
            }
        }
        .onAppear {
            startBubbles()
        }
    }
    
    private func startBubbles() {
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            let bubble = Bubble(
                x: CGFloat.random(in: 0...bounds.width),
                y: bounds.height + 20,
                size: CGFloat.random(in: 4...10),
                speed: Double.random(in: 3...6)
            )
            bubbles.append(bubble)
            
            // 上昇アニメーション
            withAnimation(.linear(duration: bubble.speed)) {
                if let index = bubbles.firstIndex(where: { $0.id == bubble.id }) {
                    bubbles[index].y = -20
                }
            }
            
            // 削除
            DispatchQueue.main.asyncAfter(deadline: .now() + bubble.speed) {
                bubbles.removeAll { $0.id == bubble.id }
            }
        }
    }
}

// MARK: - 水槽ヘッダー

struct AquariumHeaderView: View {
    let threadCount: Int
    let onlineFriends: Int
    @Binding var filterCategory: ThreadCategory?
    @Binding var isFilterMode: Bool
    @Binding var showCreateThread: Bool
    
    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("ホーム")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    
                    HStack(spacing: 16) {
                        // スレッド数
                        HStack(spacing: 6) {
                            Image(systemName: "fish.fill")
                                .font(.caption)
                                .foregroundColor(.cyan)
                            Text("\(threadCount)匹")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.cyan.opacity(0.2))
                        .clipShape(Capsule())
                        
                        // オンラインフレンド数
                        HStack(spacing: 6) {
                            Image(systemName: "person.2.fill")
                                .font(.caption)
                                .foregroundColor(.green)
                            Text("\(onlineFriends)人")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.green.opacity(0.2))
                        .clipShape(Capsule())
                    }
                }
                
                Spacer()
                
                HStack(spacing: 12) {
                    // フィルターボタン
                    Button(action: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.3)) { isFilterMode = true }
                    }) {
                        ZStack {
                            Circle()
                                .fill(filterCategory != nil ? filterCategory!.swiftUIColor.opacity(0.3) : Color.white.opacity(0.15))
                                .frame(width: 44, height: 44)
                            
                            if let category = filterCategory {
                                Text(category.emoji)
                                    .font(.title3)
                            } else {
                                Image(systemName: "line.3.horizontal.decrease.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundColor(.white)
                            }
                        }
                    }
                    
                    // 作成ボタン
                    Button(action: {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        withAnimation(.spring(response: 0.3)) { showCreateThread = true }
                    }) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [Color.cyan.opacity(0.8), Color.blue.opacity(0.6)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 44, height: 44)
                                .shadow(color: Color.cyan.opacity(0.5), radius: 8, x: 0, y: 4)
                            
                            Image(systemName: "plus")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                }
            }
            
            // フィルターが選択されている場合の表示
            if let category = filterCategory {
                HStack {
                    HStack(spacing: 8) {
                        Text(category.emoji)
                            .font(.title3)
                        Text(category.shortName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(category.swiftUIColor.opacity(0.3))
                    .clipShape(Capsule())
                    
                    Button(action: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.3)) {
                            filterCategory = nil
                        }
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundColor(.white.opacity(0.7))
                    }
                    
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 60)
        .padding(.bottom, 8)
    }
}

// MARK: - 魚プレビューオーバーレイ

struct FishPreviewOverlay: View {
    let thread: Thread
    @Binding var isShowing: Bool
    let onJoin: () -> Void
    let onDismiss: () -> Void
    
    var body: some View {
        ZStack {
            // 暗いオーバーレイ
            Color.black.opacity(0.75)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.spring(response: 0.3)) {
                        isShowing = false
                    }
                    onDismiss()
                }
            
            VStack(spacing: 0) {
                // 吹き出しバッジ
                HStack(spacing: 6) {
                    Text(thread.category.emoji)
                    Text(thread.category.shortName)
                        .font(.headline.weight(.bold))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(thread.category.swiftUIColor)
                .clipShape(Capsule())
                
                // 矢印
                Triangle()
                    .fill(thread.category.swiftUIColor)
                    .frame(width: 20, height: 12)
                    .rotationEffect(.degrees(180))
                
                Spacer().frame(height: 16)
                
                // プレビューカード
                FishDetailCard(thread: thread, onJoin: onJoin)
            }
            .padding(.horizontal, 24)
        }
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - 詳細カード

struct FishDetailCard: View {
    let thread: Thread
    let onJoin: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // タイトル
            HStack {
                Text(thread.category.emoji)
                    .font(.title)
                Text(thread.title)
                    .font(.title2.bold())
                    .foregroundColor(.white)
                Spacer()
            }
            
            // 情報バー
            HStack(spacing: 16) {
                Label("\(thread.messageCount)件", systemImage: "bubble.left.fill")
                Label(remainingTimeText, systemImage: "clock.fill")
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                    Text(activityText)
                }
                .foregroundColor(.orange)
            }
            .font(.caption)
            .foregroundColor(.white.opacity(0.7))
            
            Divider().background(Color.white.opacity(0.2))
            
            // 会話プレビュー
            VStack(alignment: .leading, spacing: 10) {
                Text("💬 最新の会話")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white.opacity(0.6))
                
                if thread.messages.isEmpty {
                    Text("まだ会話がありません\n最初の一言を投稿してみましょう！")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                } else {
                    ForEach(thread.messages.suffix(3)) { message in
                        PreviewMessageRow(message: message)
                    }
                }
            }
            
            Divider().background(Color.white.opacity(0.2))
            
            // 参加ボタン
            Button(action: onJoin) {
                HStack {
                    Text("参加する")
                        .font(.headline.weight(.bold))
                    Image(systemName: "arrow.right")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(thread.category.swiftUIColor)
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 28)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 28)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.3), radius: 20, y: 10)
    }
    
    private var activityText: String {
        if let latest = thread.latestMessage {
            let timeSince = Date().timeIntervalSince(latest.timestamp)
            if timeSince < 60 { return "超活発" }
            else if timeSince < 300 { return "活発" }
        }
        return "静か"
    }
    
    private var remainingTimeText: String {
        let defaultDuration: TimeInterval = 15 * 60
        if let firstMessage = thread.messages.first {
            let elapsed = Date().timeIntervalSince(firstMessage.timestamp)
            let remaining = max(0, defaultDuration - elapsed)
            let minutes = Int(remaining / 60)
            if minutes <= 0 { return "まもなく終了" }
            return "あと\(minutes)分"
        }
        return "あと15分"
    }
}

struct PreviewMessageRow: View {
    let message: Message
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(message.senderID)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                Text(message.timestamp, style: .relative)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.5))
            }
            
            Text(message.content)
                .font(.callout)
                .foregroundColor(.white.opacity(0.9))
                .lineLimit(2)
        }
        .padding(12)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - プレビュー

struct ThreadListView_Previews: PreviewProvider {
    static var previews: some View {
        ThreadListView(
            multipeerManager: MultipeerManager(),
            filterCategory: Binding.constant(nil as ThreadCategory?),
            isFilterMode: Binding.constant(false),
            showCreateThread: Binding.constant(false),
            isPreviewShowing: Binding.constant(false)
        )
    }
}
