import SwiftUI
import MultipeerConnectivity
import Combine

// MARK: - 会話画面（待機キュー復旧・投票同期・アイコン対応版）
struct ThreadDetailView: View {
    @ObservedObject var multipeerManager: MultipeerManager
    @ObservedObject var profileManager = UserProfileManager.shared
    @ObservedObject var friendManager = FriendManager.shared
    
    let thread: Thread
    let isReadOnly: Bool
    
    // --- 設定 ---
    @AppStorage("isAnonymousMode") private var isAnonymousMode = true
    @AppStorage("anonymousName") private var anonymousName = "通りすがり"
    @State private var showAnonymousSettings = false
    
    // --- 状態 ---
    @State private var localRemainingSeconds: Double = 900
    @State private var timerCancellable: AnyCancellable?
    
    @State private var isEmergencyMode: Bool = false
    @State private var blockedUsers: Set<String> = []
    
    // --- 入力・送信キュー ---
    @State private var messageText = ""
    @State private var pendingMessage: String? = nil
    @State private var queueCountdown: Int = 0
    @State private var queueTimer: AnyCancellable?
    
    // --- 参加者・他ユーザー状態 ---
    @State private var typingUsers: Set<String> = []
    @State private var onlineCount: Int = 1
    
    let refreshTimer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    
    // --- 投票 ---
    struct VoteSession {
        let type: VoteType
        let target: String?
        var yesVoters: Set<String>
        var noVoters: Set<String>
        var startTime: Date
        var isEnded: Bool = false
        var resultMessage: String? = nil
        var totalVotes: Int { yesVoters.count + noVoters.count }
    }
    
    enum VoteType: String {
        case boost = "BOOST"
        case ban = "BAN"
        case escalation = "ESCALATION"
        var title: String {
            switch self {
            case .boost: return "🔥 延長投票"
            case .ban: return "👻 追放投票"
            case .escalation: return "🚨 緊急昇格投票"
            }
        }
    }
    
    @State private var currentVote: VoteSession? = nil
    @State private var hasVoted = false
    @State private var voteTimer: AnyCancellable?
    @State private var showVoteWindow = false
    
    // UI
    @Environment(\.dismiss) private var dismiss
    @State private var showMenu = false
    @State private var showParticipantsList = false
    @State private var rippleLocation: CGPoint? = nil
    @State private var alertMessage: String? = nil
    @State private var showAlert = false
    @State private var showFriendRequestAlert = false
    @State private var friendRequestSender: String? = nil
    
    // MARK: - Computed Properties
    
    private var currentThread: Thread {
        multipeerManager.threads.first(where: { $0.id == thread.id }) ?? thread
    }
    
    private var myDisplayName: String {
        isAnonymousMode ? anonymousName : UIDevice.current.name
    }
    
    private var displayMessages: [Message] {
        currentThread.messages.filter { msg in
            let text = msg.content
            if text.hasPrefix("[CMD:") { return false }
            if text.hasPrefix("[SYS:") && !text.contains("[SYS:RESULT]") { return false }
            if blockedUsers.contains(msg.senderID) { return false }
            return true
        }
    }
    
    private var offlineParticipants: [String] {
        let connectedNames = multipeerManager.session.connectedPeers.map { $0.displayName }
        return currentThread.participants.filter { !connectedNames.contains($0) && $0 != UIDevice.current.name }
    }
    
    private var connectedPeerNames: [String] {
        multipeerManager.session.connectedPeers.map { $0.displayName }
    }
    
    private var formattedTime: String {
        if localRemainingSeconds <= 0 { return "終了" }
        let m = Int(localRemainingSeconds) / 60
        let s = Int(localRemainingSeconds) % 60
        return String(format: "%02d:%02d", m, s)
    }
    
    // メッセージ解析
    private func parseMessageContent(_ raw: String) -> (name: String?, content: String) {
        if let range = raw.range(of: "] ") {
            let prefix = raw[..<range.lowerBound]
            if prefix.hasPrefix("[N:") {
                let name = String(prefix.dropFirst(3))
                let content = String(raw[range.upperBound...])
                return (name, content)
            }
        }
        return (nil, raw)
    }
    
    // MARK: - Body
    
    var body: some View {
        ZStack(alignment: .bottom) {
            // 1. 背景
            if isEmergencyMode {
                Color.red.opacity(0.3).ignoresSafeArea()
                    .overlay(Rectangle().stroke(Color.red, lineWidth: 10))
            } else {
                ThreadAquariumBackground().ignoresSafeArea()
            }
            
            // 2. メインコンテンツ
            VStack(spacing: 0) {
                UnifiedHeader(
                    title: currentThread.title,
                    onlineCount: onlineCount,
                    offlineCount: offlineParticipants.count,
                    remainingTime: formattedTime,
                    isEmergency: isEmergencyMode,
                    isConnected: !multipeerManager.session.connectedPeers.isEmpty,
                    onBack: { dismiss() },
                    onMenu: { showMenu = true },
                    isAnonymous: isAnonymousMode
                )
                
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            Color.clear.frame(height: 20)
                            ForEach(displayMessages) { message in
                                let parsed = parseMessageContent(message.content)
                                
                                if message.content.hasPrefix("[SYS:RESULT]") {
                                    SystemMessageRow(content: message.content)
                                        .id(message.id)
                                } else {
                                    IdobataBubbleRow(
                                        name: parsed.name ?? message.senderID,
                                        originalID: message.senderID,
                                        content: parsed.content,
                                        isMe: message.senderID == UIDevice.current.name
                                    )
                                    .id(message.id)
                                    .onTapGesture(coordinateSpace: .global) { location in
                                        triggerRipple(at: location)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 100) // 入力欄のためにスペースを確保
                    }
                    .onChange(of: currentThread.messages.count) { _ in
                        parseLatestMessage()
                        if let last = currentThread.messages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }
                Spacer() // 入力欄を下に押しやる
            }
            
            // 3. 入力エリア (最前面に配置)
            VStack(spacing: 0) {
                if !typingUsers.isEmpty {
                    QueuingIndicatorView(userNames: Array(typingUsers))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .padding(.bottom, 4)
                }
                
                // 待機キューと入力バーの切り替え
                if let pendingContent = pendingMessage {
                    QueueOverlay(
                        content: pendingContent,
                        countdown: queueCountdown,
                        onCancel: cancelQueue,
                        onSendNow: executeSendNow
                    )
                    .transition(.move(edge: .bottom))
                    .zIndex(2)
                } else if !isReadOnly {
                    CockpitInputBar(
                        text: $messageText,
                        isAnonymous: isAnonymousMode,
                        currentName: myDisplayName,
                        onQueue: startQueue,
                        onBoost: { startVoteSequence(type: .boost) },
                        onSummon: {}
                    )
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
                }
            }
            .padding(.bottom, 10) // 下部マージン
            
            // 4. エフェクト
            if let loc = rippleLocation {
                RippleEffect(location: loc).allowsHitTesting(false)
            }
            
            // 5. 投票ウィンドウ (モーダル)
            if let vote = currentVote, showVoteWindow {
                Color.black.opacity(0.6).ignoresSafeArea()
                    .zIndex(99)
                    .onTapGesture { }
                
                VoteWindowView(
                    session: vote,
                    hasVoted: hasVoted,
                    totalParticipants: onlineCount,
                    onVote: { agree in castVote(agree: agree) },
                    onClose: { showVoteWindow = false }
                )
                .transition(.scale.combined(with: .opacity))
                .zIndex(100)
            }
        }
        .navigationBarHidden(true)
        .onAppear {
            loadBlockedUsers()
            syncTimeOnJoin()
            startGlobalTimer()
            updateOnlineCount()
        }
        .onDisappear {
            stopTimers()
        }
        .onReceive(refreshTimer) { _ in
            updateOnlineCount()
            parseLatestMessage()
        }
        .onReceive(multipeerManager.voteEventSubject) { (tID, note) in
            guard tID == thread.id else { return }
            handleReceivedVoteEvent(note)
        }
        
        // --- メニュー ---
        .confirmationDialog("会議メニュー", isPresented: $showMenu) {
            Button("参加者・フレンド一覧") { showParticipantsList = true }
            Button("🎭 プロフィール設定") { showAnonymousSettings = true }
            Button("🔥 延長投票 (15分)") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { startVoteSequence(type: .boost) }
            }
            Button("🚨 緊急昇格投票") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { startVoteSequence(type: .escalation) }
            }
            Menu("👻 追放投票 (村八分)...") {
                if connectedPeerNames.isEmpty {
                    Text("対象なし")
                } else {
                    ForEach(connectedPeerNames, id: \.self) { name in
                        Button(name) { startVoteSequence(type: .ban, target: name) }
                    }
                }
            }
            Button("キャンセル", role: .cancel) {}
        }
        .alert("プロフィール設定", isPresented: $showAnonymousSettings) {
            TextField("表示名", text: $anonymousName)
            Button(isAnonymousMode ? "匿名モードをOFFにする" : "匿名モードをONにする") { isAnonymousMode.toggle() }
            Button("完了", role: .cancel) {}
        } message: {
            Text("現在の状態: \(isAnonymousMode ? "匿名(ON)" : "実名(OFF)")")
        }
        .sheet(isPresented: $showParticipantsList) {
            ImprovedParticipantsListView(
                onlineUsers: connectedPeerNames + [UIDevice.current.name],
                offlineUsers: offlineParticipants,
                friendManager: friendManager,
                onAddFriend: sendFriendRequest,
                onBanUser: { targetName in
                    showParticipantsList = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { startVoteSequence(type: .ban, target: targetName) }
                }
            )
            .presentationDetents([.medium, .large])
        }
        .alert("フレンド申請", isPresented: $showFriendRequestAlert) {
            Button("承認する") { if let sender = friendRequestSender { acceptFriendRequest(from: sender) } }
            Button("拒否", role: .cancel) {}
        } message: { Text("\(friendRequestSender ?? "誰か")からフレンド申請が届きました。") }
        .alert("通知", isPresented: $showAlert) { Button("OK") {} } message: { Text(alertMessage ?? "") }
    }
    
    // MARK: - Logic
    
    private func loadBlockedUsers() {
        if let saved = UserDefaults.standard.array(forKey: "blocked_users") as? [String] { blockedUsers = Set(saved) }
    }
    private func banUser(_ name: String) {
        blockedUsers.insert(name)
        UserDefaults.standard.set(Array(blockedUsers), forKey: "blocked_users")
        alertMessage = "決定: \(name)を追放しました。"; showAlert = true
    }
    
    private func syncTimeOnJoin() {
        let expiryDate = currentThread.lastUpdate.addingTimeInterval(15 * 60)
        let remaining = expiryDate.timeIntervalSince(Date())
        localRemainingSeconds = max(0, remaining)
    }
    private func startGlobalTimer() {
        timerCancellable = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect().sink { _ in
            if localRemainingSeconds > 0 { localRemainingSeconds -= 1 }
        }
    }
    private func updateOnlineCount() {
        let count = multipeerManager.session.connectedPeers.count + 1
        if onlineCount != count { onlineCount = count }
    }
    private func stopTimers() {
        timerCancellable?.cancel(); queueTimer?.cancel(); voteTimer?.cancel()
    }
    
    // MARK: - Protocol: Send & Parse
    
    private func sendP2PMessage(_ rawContent: String) {
        var contentToSend = rawContent
        if !rawContent.hasPrefix("[CMD:") && !rawContent.hasPrefix("[SYS:") {
            contentToSend = "[N:\(myDisplayName)] \(rawContent)"
        }
        multipeerManager.sendMessage(to: thread.id, content: contentToSend)
    }
    
    private func parseLatestMessage() {
        guard let lastMsg = currentThread.messages.last else { return }
        let content = lastMsg.content
        let senderID = lastMsg.senderID
        let myName = UIDevice.current.name
        
        if blockedUsers.contains(senderID) { return }
        
        // コマンド解析
        if content.hasPrefix("[CMD:TYPING:START]") && senderID != myName {
            withAnimation { let _ = typingUsers.insert(senderID) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { withAnimation { let _ = typingUsers.remove(senderID) } }
        } else if content.hasPrefix("[CMD:TYPING:END]") {
            withAnimation { let _ = typingUsers.remove(senderID) }
            
        } else if content.hasPrefix("[CMD:EXECUTE:") {
            // 【投票結果の実行同期】集計者から送られてきたコマンドを実行
            let parts = content.split(separator: ":")
            if parts.count >= 3 {
                let typeStr = String(parts[2]).replacingOccurrences(of: "]", with: "")
                
                if typeStr == "BOOST" {
                    localRemainingSeconds += 900 // 全員が時間を延長
                } else if typeStr == "ESCALATION" {
                    withAnimation { isEmergencyMode = true }
                } else if typeStr == "BAN" && parts.count >= 4 {
                    let target = String(parts[3]).replacingOccurrences(of: "]", with: "")
                    banUser(target)
                }
            }
            
        } else if content.hasPrefix("[CMD:FRIEND_REQ:TO:") {
            if let toRange = content.range(of: ":TO:"), let fromRange = content.range(of: ":FROM:") {
                let targetName = String(content[toRange.upperBound..<fromRange.lowerBound])
                let senderName = String(content[fromRange.upperBound...]).replacingOccurrences(of: "]", with: "")
                if targetName.trimmingCharacters(in: .whitespaces) == myName {
                    friendRequestSender = senderName; showFriendRequestAlert = true
                }
            }
        } else if content.hasPrefix("[CMD:FRIEND_ACCEPT:FROM:") {
            let fromName = content.replacingOccurrences(of: "[CMD:FRIEND_ACCEPT:FROM:", with: "").replacingOccurrences(of: "]", with: "")
            if senderID != myName { executeAddFriend(name: fromName) }
        }
    }
    
    // MARK: - Vote Logic
    
    private func startVoteSequence(type: VoteType, target: String? = nil) {
        startVoteLocally(type: type, target: target)
        castVote(agree: true)
    }
    private func startVoteLocally(type: VoteType, target: String?) {
        guard currentVote == nil else { return }
        currentVote = VoteSession(type: type, target: target, yesVoters: [], noVoters: [], startTime: Date())
        hasVoted = false
        showVoteWindow = true
        voteTimer?.cancel()
        voteTimer = Timer.publish(every: 300, on: .main, in: .common).autoconnect().sink { _ in endVote(timeout: true) }
    }
    private func castVote(agree: Bool) {
        guard var vote = currentVote, !hasVoted else { return }
        hasVoted = true
        if agree { vote.yesVoters.insert(myDisplayName) } else { vote.noVoters.insert(myDisplayName) }
        currentVote = vote
        
        multipeerManager.sendVoteEvent(to: thread.id, type: vote.type.rawValue, vote: agree)
        checkVoteCompletion()
    }
    private func handleReceivedVoteEvent(_ note: VoteNotification) {
        if currentVote == nil {
            if let type = VoteType(rawValue: note.type) { startVoteLocally(type: type, target: nil) }
        }
        guard var vote = currentVote else { return }
        if note.vote { vote.yesVoters.insert(note.participantName) } else { vote.noVoters.insert(note.participantName) }
        currentVote = vote
        checkVoteCompletion()
    }
    private func checkVoteCompletion() {
        guard let vote = currentVote else { return }
        if vote.totalVotes >= onlineCount && onlineCount > 0 { endVote(timeout: false) }
    }
    
    private func endVote(timeout: Bool) {
        guard var vote = currentVote, !vote.isEnded else { return }
        vote.isEnded = true
        voteTimer?.cancel()
        
        let yes = vote.yesVoters.count; let no = vote.noVoters.count
        var passed = false
        switch vote.type { case .boost, .ban, .escalation: passed = (yes > no) }
        
        let resultString = passed ? "可決" : "否決"
        let detail = "(賛成:\(yes) 反対:\(no))"
        vote.resultMessage = "結果: \(resultString) \(detail)"
        currentVote = vote
        
        sendP2PMessage("[SYS:RESULT] \(vote.type.title)は【\(resultString)】されました。\(detail)")
        
        // 【重要】最後に投票して可決させたユーザー（集計者）が、実行コマンドを送る
        if passed {
            // まず自分の画面で実行
            executeVoteAction(type: vote.type, target: vote.target)
            
            // 全員に実行指示を送信
            var cmd = "[CMD:EXECUTE:\(vote.type.rawValue)]"
            if let tgt = vote.target { cmd = "[CMD:EXECUTE:\(vote.type.rawValue):\(tgt)]" }
            sendP2PMessage(cmd)
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            self.showVoteWindow = false; self.currentVote = nil
        }
    }
    
    private func executeVoteAction(type: VoteType, target: String?) {
        if type == .boost { localRemainingSeconds += 900 }
        else if type == .escalation { withAnimation { isEmergencyMode = true } }
        else if type == .ban, let tgt = target { banUser(tgt) }
    }
    
    // MARK: - Friend & Queue
    
    private func sendFriendRequest(to name: String) {
        multipeerManager.sendFriendRequest(to: name)
        alertMessage = "\(name)さんに申請を送信しました。"; showAlert = true
    }
    private func acceptFriendRequest(from name: String) {
        let myName = UIDevice.current.name
        sendP2PMessage("[CMD:FRIEND_ACCEPT:FROM:\(myName)]")
        executeAddFriend(name: name)
    }
    private func executeAddFriend(name: String) {
        if !friendManager.isFriend(name) {
            let dummyKey = Data("dummy_\(name)".utf8)
            let newFriend = Friend(id: UUID(), deviceName: name, publicKeyData: dummyKey, trustScore: 50, addedDate: Date(), lastSeenDate: Date(), notes: "井戸端", isFavorite: false, totalInteractions: 0, verifiedMessages: 0, unverifiedMessages: 0)
            friendManager.addFriend(newFriend)
        }
    }
    
    private func startQueue() {
        guard !messageText.isEmpty else { return }
        pendingMessage = messageText
        messageText = ""
        queueCountdown = 5
        
        // タイピング開始を通知
        multipeerManager.sendTypingState(to: thread.id, isTyping: true)
        
        queueTimer?.cancel()
        queueTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect().sink { _ in
            if self.queueCountdown > 0 {
                self.queueCountdown -= 1
            } else {
                self.executeSendNow()
            }
        }
    }
    
    private func executeSendNow() {
        if let content = pendingMessage {
            sendP2PMessage(content)
            let impact = UIImpactFeedbackGenerator(style: .medium); impact.impactOccurred()
        }
        resetQueue()
    }
    
    private func cancelQueue() {
        if let content = pendingMessage { messageText = content }
        resetQueue()
    }
    
    private func resetQueue() {
        multipeerManager.sendTypingState(to: thread.id, isTyping: false)
        pendingMessage = nil
        queueTimer?.cancel(); queueTimer = nil
    }
    
    private func triggerRipple(at location: CGPoint) {
        rippleLocation = location
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { if rippleLocation == location { rippleLocation = nil } }
    }
}

// MARK: - UI Components

// 安全のためここに定義（Models.swiftにある場合は重複しないよう注意）
enum AnonymousAvatar: String, CaseIterable, Codable {
    case fish = "🐟"; case octopus = "🐙"; case turtle = "🐢"; case dolphin = "🐬"; case whale = "🐳"
    case crab = "🦀"; case shrimp = "🦐"; case squid = "🦑"; case blowfish = "🐡"; case shark = "🦈"
    
    static func getIcon(for name: String) -> String {
        let hash = abs(name.hashValue)
        let index = hash % allCases.count
        return allCases[index].rawValue
    }
}

struct IdobataBubbleRow: View {
    let name: String
    let originalID: String
    let content: String
    let isMe: Bool
    
    var body: some View {
        HStack(alignment: .bottom) {
            if !isMe {
                VStack(spacing: 2) {
                    Text(AnonymousAvatar.getIcon(for: originalID))
                        .font(.system(size: 24))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(.white.opacity(0.8)))
                    Text(name.prefix(4)).font(.caption2).foregroundColor(.white.opacity(0.7))
                }
            }
            VStack(alignment: isMe ? .trailing : .leading, spacing: 2) {
                Text(content).font(.body).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(isMe ? Color.cyan.opacity(0.4) : Color.white.opacity(0.15))
                    .cornerRadius(18).foregroundColor(.white).shadow(color: Color.black.opacity(0.2), radius: 3, x: 0, y: 2)
            }
            if isMe { Spacer() }
        }.frame(maxWidth: .infinity, alignment: isMe ? .trailing : .leading)
    }
}

// 以前の待機キューデザイン（復元版）
struct QueueOverlay: View {
    let content: String; let countdown: Int; let onCancel: () -> Void; let onSendNow: () -> Void
    var body: some View {
        VStack(spacing: 15) {
            HStack {
                Image(systemName: "hourglass").foregroundColor(.cyan)
                Text("送信待機中...").font(.headline).bold().foregroundColor(.cyan)
            }
            Text(content)
                .font(.body).foregroundColor(.white)
                .lineLimit(2)
                .padding(.horizontal)
            
            Text("\(countdown)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .padding()
            
            HStack(spacing: 40) {
                Button(action: onCancel) {
                    VStack {
                        Image(systemName: "xmark.circle.fill").font(.title).foregroundColor(.red)
                        Text("キャンセル").font(.caption).foregroundColor(.gray)
                    }
                }
                Button(action: onSendNow) {
                    VStack {
                        Image(systemName: "paperplane.circle.fill").font(.title).foregroundColor(.green)
                        Text("今すぐ送信").font(.caption).foregroundColor(.gray)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.85)) // 黒背景に戻す
        .cornerRadius(20)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.cyan.opacity(0.5), lineWidth: 1))
        .padding(.horizontal)
        .shadow(radius: 10)
    }
}

// 他コンポーネント（変更なし）
struct ThreadAquariumBackground: View {
    struct Bubble: Identifiable { let id = UUID(); var x: CGFloat; var y: CGFloat; var scale: CGFloat; var opacity: Double; var speed: CGFloat }
    @State private var bubbles: [Bubble] = []
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    var body: some View {
        GeometryReader { g in
            ZStack {
                LinearGradient(gradient: Gradient(colors: [Color(red: 0, green: 0.1, blue: 0.3), Color(red: 0, green: 0.4, blue: 0.6)]), startPoint: .top, endPoint: .bottom)
                ForEach(bubbles) { b in Circle().fill(Color.white.opacity(b.opacity)).frame(width: 20*b.scale, height: 20*b.scale).position(x: b.x, y: b.y) }
            }
            .onReceive(timer) { _ in
                for i in bubbles.indices { bubbles[i].y -= bubbles[i].speed }
                bubbles.removeAll { $0.y < -50 }
                if bubbles.count < 15 && Double.random(in: 0...1) < 0.2 {
                    bubbles.append(Bubble(x: CGFloat.random(in: 0...g.size.width), y: g.size.height+20, scale: CGFloat.random(in: 0.5...1.5), opacity: Double.random(in: 0.1...0.4), speed: CGFloat.random(in: 2...5)))
                }
            }
        }
    }
}

struct VoteWindowView: View {
    let session: ThreadDetailView.VoteSession; let hasVoted: Bool; let totalParticipants: Int; let onVote: (Bool) -> Void; let onClose: () -> Void
    var color: Color { switch session.type { case .boost: return .orange; case .ban: return .purple; case .escalation: return .red } }
    var body: some View {
        VStack(spacing: 20) {
            HStack { Text("投票数: \(session.totalVotes) / 母数: \(totalParticipants)").font(.caption).foregroundColor(.white.opacity(0.7)); Spacer(); Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.white.opacity(0.6)) } }
            Image(systemName: "bolt.badge.clock").font(.system(size: 50)).foregroundColor(color)
            Text(session.type.title).font(.title).bold().foregroundColor(.white)
            if let target = session.target { Text("対象: \(target)").font(.headline).foregroundColor(.white.opacity(0.9)) }
            if let result = session.resultMessage {
                Text(result).font(.headline).padding().background(Color.white.opacity(0.2)).cornerRadius(10).foregroundColor(.white)
            } else {
                HStack(spacing: 40) {
                    VStack { Text("賛成").font(.caption).foregroundColor(.gray); Text("\(session.yesVoters.count)").font(.largeTitle).bold().foregroundColor(.green) }
                    VStack { Text("反対").font(.caption).foregroundColor(.gray); Text("\(session.noVoters.count)").font(.largeTitle).bold().foregroundColor(.red) }
                }
                if !hasVoted {
                    HStack(spacing: 20) {
                        Button(action: { onVote(false) }) { Text("反対").frame(maxWidth: .infinity).padding().background(Color.white.opacity(0.1)).cornerRadius(10).foregroundColor(.white) }
                        Button(action: { onVote(true) }) { Text("賛成").frame(maxWidth: .infinity).padding().background(color).cornerRadius(10).foregroundColor(.white) }
                    }
                } else { Text("投票済み").foregroundColor(.gray) }
            }
        }.padding(24).background(.ultraThinMaterial).cornerRadius(24).overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.5), lineWidth: 1)).padding(30)
    }
}

struct UnifiedHeader: View {
    let title: String; let onlineCount: Int; let offlineCount: Int; let remainingTime: String; let isEmergency: Bool; let isConnected: Bool; let onBack: () -> Void; let onMenu: () -> Void; var isAnonymous: Bool
    var body: some View {
        HStack {
            Button(action: onBack) { Image(systemName: "chevron.left").foregroundColor(.white).padding(10).background(Circle().fill(.ultraThinMaterial)) }
            Spacer()
            VStack {
                HStack {
                    if isAnonymous { Image(systemName: "theatermasks.fill").foregroundColor(.yellow).font(.caption) }
                    Text(title).font(.headline).foregroundColor(isEmergency ? .red : .white)
                }
                HStack {
                    Circle().fill(isConnected ? Color.green : Color.red).frame(width: 8, height: 8)
                    Label(remainingTime, systemImage: "timer").monospacedDigit()
                    Text("●\(onlineCount) (\(offlineCount))")
                }.font(.caption2).foregroundColor(.white.opacity(0.8))
            }
            Spacer()
            Button(action: onMenu) { Image(systemName: "list.bullet").foregroundColor(.white).padding(10).background(Circle().fill(.ultraThinMaterial)) }
        }.padding().background(Color.black.opacity(0.3)).padding(.top, 40)
    }
}

struct CockpitInputBar: View {
    @Binding var text: String; var isAnonymous: Bool; var currentName: String; let onQueue: () -> Void; let onBoost: () -> Void; let onSummon: () -> Void
    var isTyping: Bool { !text.isEmpty }
    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(spacing: 8) {
                Button(action: onBoost) { Image(systemName: "bolt.fill").foregroundColor(isTyping ? .orange : .gray).frame(width: 36, height: 36).background(Color.black.opacity(0.2)).clipShape(Circle()).overlay(Circle().stroke(isTyping ? Color.orange : Color.clear, lineWidth: 1)) }
                Button(action: onSummon) { Image(systemName: "wave.3.left").foregroundColor(isTyping ? .yellow : .gray).frame(width: 36, height: 36).background(Color.black.opacity(0.2)).clipShape(Circle()) }
            }.padding(.bottom, 6)
            HStack {
                TextField(isAnonymous ? "匿名(\(currentName))" : "送信...", text: $text).foregroundColor(.white).submitLabel(.send).onSubmit(onQueue)
                Button(action: onQueue) { Image(systemName: !text.isEmpty ? "paperplane.fill" : "paperplane").foregroundColor(isTyping ? .cyan : .gray).scaleEffect(!text.isEmpty ? 1.1 : 1.0) }.disabled(!isTyping)
            }.padding(.horizontal, 16).frame(height: 56).background(.ultraThinMaterial).clipShape(RoundedRectangle(cornerRadius: 28)).shadow(radius: 5)
        }.padding(.horizontal).padding(.vertical, 10).background(LinearGradient(colors: [Color.black.opacity(0.5), Color.clear], startPoint: .bottom, endPoint: .top))
    }
}

struct QueuingIndicatorView: View {
    let userNames: [String]
    var body: some View {
        HStack { Image(systemName: "pencil").foregroundColor(.cyan); Text(userNames.joined(separator:", ") + " が入力中...").font(.caption).foregroundColor(.cyan) }
        .padding(8).background(.ultraThinMaterial).cornerRadius(10)
    }
}

struct SystemMessageRow: View {
    let content: String
    var body: some View {
        Text(content.replacingOccurrences(of: "[SYS:RESULT] ", with: ""))
            .font(.caption).bold().padding(8).background(Capsule().fill(Color.white.opacity(0.2))).foregroundColor(.white).padding(.vertical, 4)
    }
}

struct ImprovedParticipantsListView: View {
    let onlineUsers: [String]; let offlineUsers: [String]; let friendManager: FriendManager; let onAddFriend: (String) -> Void; let onBanUser: (String) -> Void
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationView {
            List {
                Section(header: Text("オンライン")) { ForEach(onlineUsers, id: \.self) { name in ParticipantRow(name: name, isOnline: true, friendManager: friendManager, onAdd: onAddFriend, onBan: onBanUser) } }
                Section(header: Text("オフライン")) { ForEach(offlineUsers, id: \.self) { name in Text(name).foregroundStyle(.secondary) } }
            }.navigationTitle("参加者").toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる"){ dismiss() } } }
        }
    }
}

struct ParticipantRow: View {
    let name: String; let isOnline: Bool; let friendManager: FriendManager; let onAdd: (String) -> Void; let onBan: (String) -> Void
    var body: some View {
        HStack {
            Circle().fill(isOnline ? Color.green : Color.gray).frame(width: 8, height: 8)
            Text(name)
            Spacer()
            if friendManager.isFriend(name) { Text("フレンド").font(.caption).foregroundColor(.blue) } else { Button("申請") { onAdd(name) }.buttonStyle(.bordered) }
            Menu { Button("追放", role: .destructive) { onBan(name) } } label: { Image(systemName: "ellipsis") }
        }
    }
}

struct BubblesOverlay: View { var body: some View { Color.clear } }
struct RippleEffect: View { let location: CGPoint; var body: some View { Color.clear } }

