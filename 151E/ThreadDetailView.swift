import SwiftUI
import MultipeerConnectivity
import WebKit
import AVKit

// MARK: - 会話画面（井戸端会議UI）
struct ThreadDetailView: View {
    @ObservedObject var multipeerManager: MultipeerManager
    @ObservedObject var profileManager = UserProfileManager.shared
    let thread: Thread
    @State private var messageText = ""
    @State private var myQueue: String? = nil
    @State private var countdown = 8
    @State private var queueTimer: Timer?
    @State private var remainingTime: TimeInterval = 15 * 60
    @State private var remainingTimer: Timer?
    @Environment(\.dismiss) private var dismiss
    @State private var showMenu = false
    @State private var showParticipants = false
    @State private var showCopyAlert = false
    @State private var showVoteSheet = false
    @State private var showReportSheet = false
    @State private var reportTarget: String? = nil
    @State private var showProfileSettings = false
    
    // キャッシュ用
    @State private var cachedThread: Thread?
    @State private var cachedParticipantCount: Int = 1
    
    private var currentThread: Thread {
        if let cached = cachedThread, cached.id == thread.id, cached.lastUpdate == multipeerManager.threads.first(where: { $0.id == thread.id })?.lastUpdate {
            return cached
        }
        let foundThread = multipeerManager.threads.first(where: { $0.id == thread.id }) ?? thread
        cachedThread = foundThread
        return foundThread
    }
    
    private var typingUsersInThread: Set<String> { multipeerManager.typingUsers[thread.id] ?? [] }
    
    // 入力中のユーザー名リスト（自分含む）
    private var typingUserNames: [String] {
        var names = Array(typingUsersInThread)
        if myQueue != nil {
            names.append(UIDevice.current.name)
        }
        return names.sorted()
    }
    
    private var participants: [ChatParticipant] {
        let me = UIDevice.current.name
        
        // アクティブな参加者（接続中または自分自身）
        let activeParticipants = multipeerManager.getActiveParticipants(for: thread.id)
        let activeSet = Set(activeParticipants + [me])
        
        // 接続中のピアの名前セット（キャッシュ済み）
        let connectedNames = Set(multipeerManager.connectedPeers.map { $0.displayName })
        
        // アクティブな参加者のみを表示
        return activeSet.sorted().map { name in
            let isConnected = connectedNames.contains(name) || name == me
            let profile = profileManager.getProfile(for: name)
            return ChatParticipant(
                name: name,
                isMe: name == me,
                isTyping: name == me ? myQueue != nil : typingUsersInThread.contains(name),
                isConnected: isConnected,
                displayName: profile?.displayName,
                iconEmoji: profile?.iconEmoji
            )
        }
    }
    
    // 実際の接続人数（接続中のピア + 自分）
    private var actualParticipantCount: Int {
        let count = multipeerManager.connectedPeers.count + 1
        if count != cachedParticipantCount {
            cachedParticipantCount = count
        }
        return cachedParticipantCount
    }
    
    var body: some View {
        ZStack {
            // 水のグラデーション背景
            LinearGradient(
                colors: [Color(red: 0.3, green: 0.5, blue: 0.9), Color(red: 0.2, green: 0.4, blue: 0.8)],
                startPoint: .top,
                endPoint: .bottom
            ).ignoresSafeArea()
            
            BubbleEffectView()
            
            VStack(spacing: 0) {
                // ヘッダー
                ChatHeader(
                    thread: currentThread,
                    participantCount: actualParticipantCount,
                    remainingTime: remainingTime,
                    onBack: { dismiss() },
                    onMenu: { showMenu = true }
                )
                
                // メインエリア
                GeometryReader { geo in
                    ZStack {
                        // 参加者アイコン（上部）
                        ParticipantsView(
                            participants: participants,
                            categoryColor: currentThread.category.swiftUIColor,
                            containerSize: geo.size
                        )
                        
                        // 会話ウィンドウ（中央）
                        ConversationWindow(
                            messages: currentThread.messages.filter { !$0.isExpired },
                            categoryColor: currentThread.category.swiftUIColor,
                            typingUsers: typingUserNames,
                            multipeerManager: multipeerManager
                        )
                        .frame(maxWidth: geo.size.width * 0.9, maxHeight: geo.size.height * 0.55)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2 + 30)
                    }
                }
                
                // 下部エリア
                VStack(spacing: 0) {
                    if let queueText = myQueue {
                        MyQueueView(text: queueText, countdown: countdown, onCancel: cancelQueue)
                    }
                    ChatInputBar(
                        text: $messageText,
                        isInQueue: myQueue != nil,
                        categoryColor: currentThread.category.swiftUIColor,
                        onSend: addToQueue
                    )
                }
            }
        }
        .navigationBarHidden(true)
        .onAppear {
            startRemainingTimer()
            multipeerManager.joinThread(thread.id)
            // キャッシュを初期化
            cachedThread = currentThread
            cachedParticipantCount = actualParticipantCount
        }
        .onDisappear {
            queueTimer?.invalidate()
            remainingTimer?.invalidate()
            if myQueue != nil {
                multipeerManager.sendTypingStatus(threadID: thread.id, isTyping: false)
            }
            // キャッシュをクリア
            cachedThread = nil
        }
        .onChange(of: multipeerManager.threads) { _, _ in
            // スレッドが更新されたらキャッシュを無効化
            cachedThread = nil
        }
        .onChange(of: multipeerManager.connectedPeers.count) { _, _ in
            // 接続数が変わったらキャッシュを更新
            cachedParticipantCount = actualParticipantCount
        }
        .confirmationDialog("メニュー", isPresented: $showMenu, titleVisibility: .visible) {
            Button("スレッド情報", action: { showParticipants = true })
            Button("延長投票", action: { showVoteSheet = true })
            Button("📌昇格", action: { /* 実装 */ })
            Button("ピン留め", action: { /* 実装 */ })
            Button("ミュート", action: { /* 実装 */ })
            Button("参加者リスト", action: { showParticipants = true })
            Button("コピー（スレッドID）", action: { UIPasteboard.general.string = thread.id.uuidString; showCopyAlert = true })
            Button("退出", role: .destructive, action: { dismiss() })
            if isAdmin {
                Button("スレッド削除", role: .destructive, action: { /* 実装 */ })
            }
            Button("プロフィール設定", action: { showProfileSettings = true })
            Button("通報", action: { showReportSheet = true })
            Button("キャンセル", role: .cancel) {}
        }
        .alert("スレッドIDをコピーしました", isPresented: $showCopyAlert) { Button("OK", role: .cancel) {} }
        .sheet(isPresented: $showParticipants) {
            ParticipantsSheet(participants: participants)
        }
        .sheet(isPresented: $showVoteSheet) {
            VoteSheet(
                threadTitle: currentThread.title,
                participants: participants.map { $0.name },
                votes: Binding(
                    get: { multipeerManager.votes[currentThread.id] ?? [:] },
                    set: { multipeerManager.votes[currentThread.id] = $0 }
                ),
                isPresented: $showVoteSheet,
                onVote: { name, result in
                    // P2Pで投票を送信
                    multipeerManager.sendVote(threadID: currentThread.id, vote: result)
                    // ローカル状態を更新
                    if multipeerManager.votes[currentThread.id] == nil {
                        multipeerManager.votes[currentThread.id] = [:]
                    }
                    multipeerManager.votes[currentThread.id]?[name] = result
                }
            )
        }
        .sheet(isPresented: $showReportSheet) {
            ReportSheet(
                thread: currentThread,
                participants: participants,
                isPresented: $showReportSheet,
                onReport: { deviceName, reason, description in
                    let report = UserReport(
                        reportedDeviceName: deviceName,
                        reportedPublicKey: nil, // 必要に応じて取得
                        reporterDeviceName: UIDevice.current.name,
                        reportReason: reason,
                        description: description,
                        threadID: currentThread.id
                    )
                    multipeerManager.reportUser(report)
                }
            )
        }
        .sheet(isPresented: $showProfileSettings) {
            ProfileSettingsView()
        }
    }
    
    private func addToQueue() {
        guard !messageText.isEmpty else { return }
        myQueue = messageText
        messageText = ""
        countdown = 8
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        multipeerManager.sendTypingStatus(threadID: thread.id, isTyping: true)
        queueTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
            if countdown > 0 { countdown -= 1 }
            else { sendMessage(); timer.invalidate() }
        }
    }
    
    private func sendMessage() {
        guard let text = myQueue else { return }
        multipeerManager.sendMessage(text, to: thread.id, priority: .normal)
        myQueue = nil
        countdown = 8
        multipeerManager.sendTypingStatus(threadID: thread.id, isTyping: false)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    
    private func cancelQueue() {
        queueTimer?.invalidate()
        myQueue = nil
        countdown = 8
        multipeerManager.sendTypingStatus(threadID: thread.id, isTyping: false)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    
    private func startRemainingTimer() {
        let elapsed = Date().timeIntervalSince(currentThread.createdAt)
        remainingTime = max(0, 15 * 60 - elapsed)
        remainingTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            let elapsed = Date().timeIntervalSince(currentThread.createdAt)
            remainingTime = max(0, 15 * 60 - elapsed)
        }
    }
    
    private var isAdmin: Bool {
        // 管理者判定（例: スレッド作成者）
        currentThread.participants.first == UIDevice.current.name
    }
}

// MARK: - 参加者モデル
struct ChatParticipant: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let isMe: Bool
    var isTyping: Bool
    var isConnected: Bool = true
    var displayName: String?
    var iconEmoji: String?
    func hash(into hasher: inout Hasher) { hasher.combine(name) }
    static func == (lhs: ChatParticipant, rhs: ChatParticipant) -> Bool { lhs.name == rhs.name }
}

// MARK: - ヘッダー
struct ChatHeader: View {
    let thread: Thread
    let participantCount: Int
    let remainingTime: TimeInterval
    let onBack: () -> Void
    let onMenu: () -> Void
    
    private var remainingTimeText: String {
        let m = Int(remainingTime) / 60
        let s = Int(remainingTime) % 60
        return String(format: "あと%d分%02d秒", m, s)
    }
    
    var body: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.primary)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text("\(thread.category.emoji) \(thread.title)")
                    .font(.headline.weight(.bold))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Label("\(participantCount)人", systemImage: "person.2.fill")
                    Label(remainingTimeText, systemImage: "clock.fill")
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
            
            Spacer()
            
            HStack(spacing: 8) {
                Button(action: { /* 延長投票 */ }) {
                    Text("延長投票")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.blue)
                        .clipShape(Capsule())
                }
                Button(action: { /* 緊急昇格 */ }) {
                    Text("📌昇格")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.purple)
                        .clipShape(Capsule())
                }
                Button(action: onMenu) {
                    Image(systemName: "ellipsis.circle")
                        .font(.title2)
                        .foregroundColor(.primary)
                        .padding(.leading, 2)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial)
    }
}

// MARK: - 参加者ビュー
struct ParticipantsView: View {
    let participants: [ChatParticipant]
    let categoryColor: Color
    let containerSize: CGSize
    
    private func calculatePositions() -> [CGPoint] {
        let topY = containerSize.height * 0.08
        let midY = containerSize.height * 0.22
        let leftX = containerSize.width * 0.18
        let centerX = containerSize.width * 0.5
        let rightX = containerSize.width * 0.82
        
        switch participants.count {
        case 1: return [CGPoint(x: centerX, y: topY)]
        case 2: return [CGPoint(x: leftX, y: topY), CGPoint(x: rightX, y: topY)]
        case 3: return [CGPoint(x: leftX, y: topY), CGPoint(x: centerX, y: topY), CGPoint(x: rightX, y: topY)]
        case 4: return [CGPoint(x: leftX, y: topY), CGPoint(x: rightX, y: topY), CGPoint(x: leftX, y: midY), CGPoint(x: rightX, y: midY)]
        default: return [CGPoint(x: leftX, y: topY), CGPoint(x: centerX, y: topY), CGPoint(x: rightX, y: topY), CGPoint(x: leftX, y: midY), CGPoint(x: rightX, y: midY)]
        }
    }
    
    var body: some View {
        let positions = calculatePositions()
        ZStack {
            ForEach(Array(participants.enumerated()), id: \.element.name) { index, participant in
                if index < positions.count {
                    ParticipantIcon(participant: participant, categoryColor: categoryColor)
                        .position(x: positions[index].x, y: positions[index].y)
                }
            }
        }
        .frame(width: containerSize.width, height: containerSize.height)
    }
}

// MARK: - 参加者アイコン（光るリング + 入力中バッジ）
struct ParticipantIcon: View {
    let participant: ChatParticipant
    let categoryColor: Color
    @State private var pulseOpacity: Double = 0.3
    
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                // 待機中: 光るリング
                if participant.isTyping {
                    Circle()
                        .stroke(categoryColor, lineWidth: 3)
                        .frame(width: 52, height: 52)
                        .opacity(pulseOpacity)
                    Circle()
                        .stroke(categoryColor.opacity(0.4), lineWidth: 6)
                        .frame(width: 60, height: 60)
                        .opacity(pulseOpacity * 0.5)
                }
                
                // アイコン背景
                Circle()
                    .fill(participant.isTyping ? categoryColor.opacity(0.25) : (participant.isConnected ? Color.black.opacity(0.3) : Color.gray.opacity(0.2)))
                    .frame(width: 46, height: 46)
                
                // 接続状態インジケーター
                if !participant.isConnected {
                    Circle()
                        .stroke(Color.red, lineWidth: 2)
                        .frame(width: 46, height: 46)
                }
                
                // 絵文字
                Text(participant.iconEmoji ?? (participant.isMe ? "👤" : "😊"))
                    .font(.system(size: 26))
            }
            
            // 名前
            Text(participant.isMe ? (participant.displayName ?? "You") : (participant.displayName ?? String(participant.name.prefix(6))))
                .font(.caption2.weight(.medium))
                .foregroundColor(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.5))
                .clipShape(Capsule())
            
            // 待機中: 「入力中...」バッジ
            if participant.isTyping {
                Text("入力中...")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(categoryColor))
            }
        }
        .onAppear {
            if participant.isTyping { startPulse() }
        }
        .onChange(of: participant.isTyping) { _, newVal in
            if newVal { startPulse() } else { pulseOpacity = 0.3 }
        }
    }
    
    private func startPulse() {
        withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
            pulseOpacity = 1.0
        }
    }
}

// MARK: - 会話ウィンドウ
struct ConversationWindow: View {
    let messages: [Message]
    let categoryColor: Color
    let typingUsers: [String]
    let multipeerManager: MultipeerManager
    
    private var typingUsersText: String {
        let names = typingUsers.map { $0 == UIDevice.current.name ? "あなた" : String($0.prefix(6)) }
        if names.count == 1 {
            return "\(names[0])が入力中..."
        } else if names.count == 2 {
            return "\(names[0])と\(names[1])が入力中..."
        } else {
            return "\(names.count)人が入力中..."
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("💬 会話")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, typingUsers.isEmpty ? 6 : 2)
            
            // 入力中表示
            if !typingUsers.isEmpty {
                HStack(spacing: 6) {
                    TypingDotsView(color: categoryColor)
                    Text(typingUsersText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
            }
            
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(messages) { message in
                            ChatMessageRow(message: message, categoryColor: categoryColor, multipeerManager: multipeerManager)
                                .id(message.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last {
                        withAnimation(.spring(response: 0.3)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
        )
    }
}

// MARK: - メッセージ行
struct ChatMessageRow: View {
    let message: Message
    let categoryColor: Color
    let multipeerManager: MultipeerManager
    @State private var showReactions = false
    @State private var showWatchParty = false
    
    private static let deviceName = UIDevice.current.name
    private static let urlRegex = try? NSRegularExpression(pattern: "https?://[\\w./?=&%-]+", options: [])
    
    private var deviceName: String { Self.deviceName }
    private var isMe: Bool { message.senderID == deviceName }
    
    private var videoURL: URL? {
        // メッセージから動画URLを抽出（正規表現をキャッシュ）
        let text = message.content
        guard let regex = Self.urlRegex,
              let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count)),
              let range = Range(match.range, in: text) else {
            return nil
        }
        let urlString = String(text[range])
        return URL(string: urlString)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                let profileManager = UserProfileManager.shared
                let iconEmoji = profileManager.getIconEmoji(for: message.senderID)
                let displayName = profileManager.getDisplayName(for: message.senderID)
                Text(iconEmoji).font(.title3)
                Text(isMe ? (profileManager.myProfile?.displayName ?? "You") : displayName).font(.subheadline.weight(.semibold))
                Text("· \(timeAgo(message.timestamp))").font(.caption).foregroundColor(.secondary)
            }
            
            Text(message.content)
                .font(.body)
                .foregroundColor(.primary)
                .padding(.leading, 30)
            
            // 動画リンクボタン
            if let url = videoURL {
                Button(action: { showWatchParty = true }) {
                    HStack {
                        Image(systemName: "play.rectangle.fill").foregroundColor(.red)
                        Text("動画リンクを開く")
                    }
                    .padding(8)
                    .background(Color.black.opacity(0.08))
                    .cornerRadius(8)
                }
                .sheet(isPresented: $showWatchParty) {
                    WatchPartyView(url: url, multipeerManager: multipeerManager, threadID: message.threadID)
                }
            }
            
            HStack(spacing: 5) {
                ForEach(["👍", "❤️", "😂", "🤔", "🔥", "📌"], id: \.self) { emoji in
                    Button(action: { UIImpactFeedbackGenerator(style: .light).impactOccurred() }) {
                        Text(emoji)
                            .font(.system(size: 13))
                            .padding(4)
                            .background(Color.gray.opacity(0.12))
                            .clipShape(Circle())
                    }
                }
            }
            .padding(.leading, 30)
            .opacity(showReactions ? 1 : 0.4)
            
            Divider().padding(.top, 3)
        }
        .padding(.vertical, 3)
        .onTapGesture {
            withAnimation(.spring(response: 0.25)) { showReactions.toggle() }
        }
    }
    
    private func timeAgo(_ date: Date) -> String {
        let s = Int(Date().timeIntervalSince(date))
        if s < 60 { return "たった今" }
        let m = s / 60
        return m < 60 ? "\(m)分前" : "\(m / 60)時間前"
    }
}

// --- ウォッチパーティー用WebView ---
struct WebView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        let request = URLRequest(url: url)
        webView.load(request)
        return webView
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// --- ウォッチパーティー画面 ---
struct WatchPartyView: View {
    let url: URL
    @State private var currentTime: Double = 0
    @State private var isPlaying: Bool = false
    @ObservedObject var multipeerManager: MultipeerManager
    let threadID: UUID
    @State private var player: AVPlayer?
    @State private var syncTimer: Timer?
    
    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                if url.host?.contains("youtube.com") == true || url.host?.contains("youtu.be") == true {
                    WebView(url: url)
                        .frame(height: 300)
                        .cornerRadius(12)
                } else {
                    if let player = player {
                        VideoPlayer(player: player)
                            .frame(height: 300)
                            .cornerRadius(12)
                    } else {
                        ProgressView("読み込み中...")
                            .frame(height: 300)
                    }
                }
                
                HStack(spacing: 16) {
                    Button(action: togglePlayPause) {
                        HStack {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            Text(isPlaying ? "一時停止" : "再生")
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.blue)
                        .clipShape(Capsule())
                    }
                    
                    Text("再生位置: \(Int(currentTime))秒")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    Spacer()
                }
                .padding(.horizontal)
                
                // 参加者状態表示
                if let state = multipeerManager.watchPartyStates[threadID] {
                    HStack {
                        Text("同期中: \(state.isPlaying ? "再生中" : "停止中")")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal)
                }
            }
            .navigationTitle("ウォッチパーティー")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                setupPlayer()
                startSyncTimer()
            }
            .onDisappear {
                syncTimer?.invalidate()
                player?.pause()
            }
            .onChange(of: multipeerManager.watchPartyStates[threadID]) { _, newState in
                if let state = newState {
                    syncToState(state)
                }
            }
        }
    }
    
    private func setupPlayer() {
        if url.host?.contains("youtube.com") == true || url.host?.contains("youtu.be") == true {
            // YouTubeの場合はWebViewで処理
            return
        }
        
        player = AVPlayer(url: url)
        
        // 再生時間の監視
        let interval = CMTime(seconds: 0.5, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        player?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            currentTime = time.seconds
            // 定期的に状態を送信（1秒ごと）
            if Int(currentTime) % 1 == 0 {
                multipeerManager.sendWatchPartyState(
                    threadID: threadID,
                    currentTime: currentTime,
                    isPlaying: isPlaying
                )
            }
        }
    }
    
    private func togglePlayPause() {
        isPlaying.toggle()
        
        if isPlaying {
            player?.play()
        } else {
            player?.pause()
        }
        
        // P2Pで再生状態を同期
        multipeerManager.sendWatchPartyState(
            threadID: threadID,
            currentTime: currentTime,
            isPlaying: isPlaying
        )
    }
    
    private func startSyncTimer() {
        syncTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            // 定期的に状態を送信
            multipeerManager.sendWatchPartyState(
                threadID: threadID,
                currentTime: currentTime,
                isPlaying: isPlaying
            )
        }
    }
    
    private func syncToState(_ state: WatchPartyState) {
        // 他の参加者の状態に同期（自分の操作でない場合のみ）
        let timeDifference = abs(state.currentTime - currentTime)
        
        // 1秒以上の差がある場合のみ同期
        if timeDifference > 1.0 {
            currentTime = state.currentTime
            if let player = player {
                let time = CMTime(seconds: state.currentTime, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
                player.seek(to: time)
            }
        }
        
        // 再生状態を同期
        if isPlaying != state.isPlaying {
            isPlaying = state.isPlaying
            if isPlaying {
                player?.play()
            } else {
                player?.pause()
            }
        }
    }
}

// MARK: - 自分の送信待ちプール
struct MyQueueView: View {
    let text: String
    let countdown: Int
    let onCancel: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("📋 あなたの送信待ち")
                .font(.subheadline.weight(.bold))
                .foregroundColor(.secondary)
            
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("👤")
                        Text("「\(text)」").lineLimit(2)
                    }.font(.body)
                    
                    HStack(spacing: 4) {
                        Image(systemName: "clock.fill").font(.caption)
                        Text("あと \(countdown)秒").font(.subheadline.weight(.semibold))
                    }.foregroundColor(.blue)
                }
                
                Spacer()
                
                Button(action: onCancel) {
                    HStack(spacing: 3) {
                        Image(systemName: "xmark").font(.caption.weight(.bold))
                        Text("取り消し").font(.caption.weight(.semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.red)
                    .clipShape(Capsule())
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.blue.opacity(0.1)))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }
}

// MARK: - 入力バー
struct ChatInputBar: View {
    @Binding var text: String
    let isInQueue: Bool
    let categoryColor: Color
    let onSend: () -> Void
    @FocusState private var isFocused: Bool
    
    var body: some View {
        HStack(spacing: 10) {
            TextField("メッセージを入力...", text: $text)
                .font(.body)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 18)
                        .fill(Color(.systemGray6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(isFocused ? categoryColor : Color.clear, lineWidth: 2)
                        )
                )
                .focused($isFocused)
                .disabled(isInQueue)
            
            Button(action: onSend) {
                HStack(spacing: 4) {
                    Image(systemName: "paperplane.fill").font(.system(size: 14, weight: .semibold))
                    Text("送信").font(.subheadline.weight(.semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Capsule().fill(text.isEmpty || isInQueue ? Color.gray : categoryColor))
            }
            .disabled(text.isEmpty || isInQueue)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
    }
}

// MARK: - 泡エフェクト
struct BubbleEffectView: View {
    @State private var animate = false
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    Circle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: CGFloat(60 + i * 25), height: CGFloat(60 + i * 25))
                        .position(
                            x: geometry.size.width * CGFloat([0.15, 0.45, 0.8, 0.25, 0.65, 0.1, 0.9, 0.5][i]),
                            y: geometry.size.height * CGFloat([0.2, 0.4, 0.15, 0.6, 0.75, 0.85, 0.5, 0.9][i])
                        )
                        .scaleEffect(animate ? 1.15 : 0.85)
                        .opacity(animate ? 0.12 : 0.04)
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) {
                animate = true
            }
        }
        .allowsHitTesting(false)
    }
}

// 参加者リスト用シート
struct ParticipantsSheet: View {
    let participants: [ChatParticipant]
    var body: some View {
        NavigationView {
            List(participants) { p in
                HStack {
                    Text(p.isMe ? "👤" : "😊")
                    Text(p.isMe ? "You" : p.name)
                    Spacer()
                    if !p.isConnected {
                        Text("切断")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("参加者リスト")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 通報シート
struct ReportSheet: View {
    let thread: Thread
    let participants: [ChatParticipant]
    @Binding var isPresented: Bool
    let onReport: (String, ReportReason, String?) -> Void
    
    @State private var selectedParticipant: String? = nil
    @State private var selectedReason: ReportReason? = nil
    @State private var description: String = ""
    @FocusState private var isDescriptionFocused: Bool
    
    var body: some View {
        NavigationView {
            Form {
                Section("通報するユーザー") {
                    Picker("ユーザーを選択", selection: $selectedParticipant) {
                        Text("選択してください").tag(nil as String?)
                        ForEach(participants.filter { !$0.isMe }, id: \.name) { participant in
                            Text(participant.name).tag(participant.name as String?)
                        }
                    }
                }
                
                Section("通報理由") {
                    Picker("理由を選択", selection: $selectedReason) {
                        Text("選択してください").tag(nil as ReportReason?)
                        ForEach(ReportReason.allCases, id: \.self) { reason in
                            HStack {
                                Text(reason.icon)
                                Text(reason.rawValue)
                            }.tag(reason as ReportReason?)
                        }
                    }
                }
                
                Section("詳細（任意）") {
                    TextField("詳細を入力してください", text: $description, axis: .vertical)
                        .lineLimit(3...6)
                        .focused($isDescriptionFocused)
                }
                
                Section {
                    Button(action: submitReport) {
                        HStack {
                            Spacer()
                            Text("通報する")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(selectedParticipant == nil || selectedReason == nil)
                }
            }
            .navigationTitle("ユーザーを通報")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("キャンセル") {
                        isPresented = false
                    }
                }
            }
        }
    }
    
    private func submitReport() {
        guard let participant = selectedParticipant,
              let reason = selectedReason else { return }
        
        onReport(participant, reason, description.isEmpty ? nil : description)
        
        // 成功アラートを表示
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
        
        isPresented = false
    }
}

// MARK: - プロフィール設定ビュー

struct ProfileSettingsView: View {
    @ObservedObject var profileManager = UserProfileManager.shared
    @Environment(\.dismiss) var dismiss
    @State private var displayName: String = ""
    @State private var selectedEmoji: String = ""
    
    var body: some View {
        NavigationView {
            Form {
                Section("表示名") {
                    TextField("表示名を入力", text: $displayName)
                }
                
                Section("アイコン") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 16) {
                            ForEach(profileManager.availableEmojis.prefix(50), id: \.self) { emoji in
                                Button(action: {
                                    selectedEmoji = emoji
                                }) {
                                    Text(emoji)
                                        .font(.system(size: 40))
                                        .frame(width: 60, height: 60)
                                        .background(selectedEmoji == emoji ? Color.blue.opacity(0.3) : Color.clear)
                                        .clipShape(Circle())
                                }
                            }
                        }
                        .padding()
                    }
                }
                
                Section {
                    Button("保存") {
                        profileManager.updateMyProfile(
                            displayName: displayName.isEmpty ? nil : displayName,
                            iconEmoji: selectedEmoji.isEmpty ? nil : selectedEmoji
                        )
                        dismiss()
                    }
                    .disabled(displayName.isEmpty && selectedEmoji.isEmpty)
                }
            }
            .navigationTitle("プロフィール設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("閉じる") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let profile = profileManager.myProfile {
                    displayName = profile.displayName
                    selectedEmoji = profile.iconEmoji
                }
            }
        }
    }
}

// MARK: - 入力中の三点リーダーアニメーション
struct TypingDotsView: View {
    let color: Color
    @State private var dotOpacities: [Double] = [0.3, 0.3, 0.3]
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \ .self) { i in
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                    .opacity(dotOpacities[i])
            }
        }
        .onAppear { animateDots() }
    }
    private func animateDots() {
        for i in 0..<3 {
            withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true).delay(Double(i) * 0.2)) {
                dotOpacities[i] = 1.0
            }
        }
    }
}

#Preview {
    NavigationStack {
        ThreadDetailView(
            multipeerManager: MultipeerManager(),
            thread: Thread(
                id: UUID(),
                title: "泣けた「君の名は」",
                category: .crying,
                messages: [
                    Message(id: UUID(), content: "ラストシーン泣いた", timestamp: Date().addingTimeInterval(-300), senderID: "涙腺弱男", threadID: UUID(), signature: nil, publicKey: nil, isVerified: true, priority: .normal, expiresAt: Date().addingTimeInterval(900)),
                    Message(id: UUID(), content: "俺も！音楽も最高だった", timestamp: Date().addingTimeInterval(-180), senderID: "映画狂", threadID: UUID(), signature: nil, publicKey: nil, isVerified: true, priority: .normal, expiresAt: Date().addingTimeInterval(900))
                ],
                createdAt: Date().addingTimeInterval(-300)
            )
        )
    }
}
