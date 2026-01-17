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
    
    // 常に最新の状態をManagerから取得するプロパティ
    private var latestThread: Thread {
        return multipeerManager.threads.first(where: { $0.id == thread.id }) ?? thread
    }

    // --- 状態 ---
    @State private var localRemainingSeconds: Double = 900
    @State private var timerCancellable: AnyCancellable?
    
    // isEmergencyModeはスレッドカテゴリに基づく（永続化対応）
    private var isEmergencyMode: Bool {
        latestThread.category == .emergency
    }
    @State private var localEmergencyOverride: Bool = false // 一時的なオーバーライド用
    @State private var blockedUsers: Set<String> = []
    
    // --- 入力・送信キュー ---
    @State private var messageText = ""
    @State private var pendingMessage: String? = nil
    @State private var queueCountdown: Int = 0
    @State private var queueTimer: AnyCancellable?

    // --- メディア添付 ---
    @State private var selectedImage: UIImage? = nil
    @State private var selectedVideoURL: URL? = nil
    @State private var showMediaPicker = false
    @State private var showFullScreenMedia = false
    @State private var selectedMediaMessage: Message? = nil
    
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
        // UserProfileManagerから匿名プロフィールを取得（スレッドは匿名表示）
        profileManager.myAnonymousDisplayName
    }

    private var myIconEmoji: String {
        profileManager.myAnonymousIconEmoji
    }
    
    private var displayMessages: [Message] {
            // 【修正】 currentThread ではなく latestThread を使うように変更
            latestThread.messages.filter { msg in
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
    
    // Publisher for vote events bridged from NotificationCenter (avoid dynamicMember on ObservedObject)
    private var voteEventPublisher: some Publisher<VoteNotification, Never> {
        NotificationCenter.default.publisher(for: .voteEvent)
            .compactMap { notification in
                // Expecting userInfo to contain a VoteNotification under key "note"
                if let note = notification.userInfo?["note"] as? VoteNotification {
                    return note
                }
                // Or tuple payload (threadID: UUID, note: VoteNotification)
                if let threadID = notification.userInfo?["threadID"] as? UUID,
                   let n = notification.userInfo?["note"] as? VoteNotification {
                    // Attach thread id to the note if it doesn't have one (UUID.zero means unset)
                    let zeroUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
                    if n.threadID == zeroUUID {
                        return VoteNotification(threadID: threadID, participantName: n.participantName, vote: n.vote, type: n.type)
                    }
                    return n
                }
                return nil
            }
            .eraseToAnyPublisher()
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
            backgroundView
            mainContent
            inputArea
            rippleOverlay
            voteOverlay
            // フレンド呼び出しオーバーレイ（匿名スレッド参加中も表示）
            ImprovedIncomingCallOverlay(multipeerManager: multipeerManager)
        }
        .navigationBarHidden(true)
        .onAppear { onAppearSetup() }
        .onDisappear {
            stopTimers()
            // スレッドから離脱したことを他の参加者に通知
            if !isReadOnly {
                removeSelfAsParticipant()
            }
        }
        .onReceive(refreshTimer) { _ in
            updateOnlineCount()
            parseLatestMessage()
        }
        .onReceive(voteEventPublisher) { note in
            guard note.threadID == thread.id else { return }
            handleReceivedVoteEvent(note)
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("DidReceiveFriendRequest"))) { notification in
            if let senderName = notification.userInfo?["senderName"] as? String {
                friendRequestSender = senderName
                showFriendRequestAlert = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("DidReceiveTypingState"))) { notification in
            if let status = notification.userInfo?["status"] as? TypingStatusNotification,
               status.threadID == thread.id,
               status.participantName != UIDevice.current.name {
                withAnimation {
                    if status.isTyping {
                        typingUsers.insert(status.participantName)
                    } else {
                        typingUsers.remove(status.participantName)
                    }
                }
                // 5秒後に自動削除（入力終了が来なかった場合）
                if status.isTyping {
                    let nameToRemove = status.participantName
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            typingUsers = typingUsers.filter { $0 != nameToRemove }
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("ThreadParticipantsUpdated"))) { notification in
            // 参加者更新通知を受信したらオンライン人数を更新
            if let threadID = notification.userInfo?["threadID"] as? UUID,
               threadID == thread.id {
                updateOnlineCount()
            }
        }
        .confirmationDialog("会議メニュー", isPresented: $showMenu) { menuContent }
        .sheet(isPresented: $showParticipantsList) { participantsSheet }
        .alert("フレンド申請", isPresented: $showFriendRequestAlert) { friendRequestButtons } message: { friendRequestMessage }
        .alert("通知", isPresented: $showAlert) { Button("OK") {} } message: { Text(alertMessage ?? "") }
        .sheet(isPresented: $showMediaPicker) {
            MediaSelectionSheet(
                isPresented: $showMediaPicker,
                selectedImage: $selectedImage,
                selectedVideoURL: $selectedVideoURL,
                allowsVideo: true
            )
        }
        .fullScreenCover(isPresented: $showFullScreenMedia) {
            if let message = selectedMediaMessage {
                FullScreenMediaViewer(message: message, isPresented: $showFullScreenMedia)
            }
        }
        .onChange(of: selectedImage) { newImage in
            if let image = newImage {
                sendMediaImage(image)
            }
        }
        .onChange(of: selectedVideoURL) { newURL in
            if let url = newURL {
                sendMediaVideo(url)
            }
        }
    }
    
    // MARK: - Extracted Subviews

    private var backgroundView: some View {
        Group {
            if isEmergencyMode {
                Color.red.opacity(0.3)
                    .ignoresSafeArea()
                    .overlay(Rectangle().stroke(Color.red, lineWidth: 10))
            } else {
                ThreadAquariumBackground().ignoresSafeArea()
            }
        }
    }
    
    private var mainContent: some View {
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
                isAnonymous: true
            )
            messageScroll
            Spacer()
        }
    }
    
    private var messageScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 16) {
                    Color.clear.frame(height: 20)
                    ForEach(displayMessages) { message in
                        let parsed = parseMessageContent(message.content)
                        Group {
                            if message.content.hasPrefix("[SYS:RESULT]") {
                                SystemMessageRow(content: message.content)
                                    .id(message.id)
                            } else if message.hasMedia {
                                // メディアメッセージ
                                MediaBubbleRow(
                                    message: message,
                                    isMe: message.senderID == UIDevice.current.name,
                                    onTapMedia: {
                                        selectedMediaMessage = message
                                        showFullScreenMedia = true
                                    }
                                )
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
                }
                .padding(.horizontal)
                .padding(.bottom, 100)
            }
            .onChange(of: latestThread.messages.count) { _ in
                parseLatestMessage()
                if let last = latestThread.messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }
    
    private var inputArea: some View {
        VStack(spacing: 0) {
            if !typingUsers.isEmpty {
                QueuingIndicatorView(userNames: Array(typingUsers))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.bottom, 4)
            }

            // メディアプレビュー（選択中の場合）
            if selectedImage != nil || selectedVideoURL != nil {
                HStack {
                    MediaPreviewView(
                        image: selectedImage,
                        videoURL: selectedVideoURL,
                        onRemove: {
                            selectedImage = nil
                            selectedVideoURL = nil
                        }
                    )
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }

            Group {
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
                    CockpitInputBarWithMedia(
                        text: $messageText,
                        isAnonymous: true,
                        currentName: myDisplayName,
                        hasMediaAttachment: selectedImage != nil || selectedVideoURL != nil,
                        onQueue: startQueue,
                        onBoost: { startVoteSequence(type: .boost) },
                        onSummon: {},
                        onMediaPicker: { showMediaPicker = true },
                        onTypingChanged: { isTyping in
                            multipeerManager.sendTypingState(to: thread.id, isTyping: isTyping, user: myDisplayName)
                        }
                    )
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
                }
            }
        }
        .padding(.bottom, 10)
    }
    
    private var rippleOverlay: some View {
        Group {
            if let loc = rippleLocation {
                RippleEffect(location: loc).allowsHitTesting(false)
            }
        }
    }
    
    private var voteOverlay: some View {
        Group {
            if let vote = currentVote, showVoteWindow {
                ZStack {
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
        }
    }
    
    // MARK: - Extracted Modifiers Content
    
    private var menuContent: some View {
        Group {
            Button("参加者・フレンド一覧") { showParticipantsList = true }
            // 読み取り専用モードでは保存・投票機能を非表示
            if !isReadOnly {
                Button("💾 このスレッドをローカル保存") {
                    saveThreadLocally()
                }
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
            }
            Button("キャンセル", role: .cancel) {}
        }
    }

    private func saveThreadLocally() {
        StorageManager.shared.saveThread(currentThread)
        alertMessage = "スレッドをローカルに保存しました"
        showAlert = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    
    
    private var participantsSheet: some View {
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
    
    private var friendRequestButtons: some View {
        Group {
            Button("承認する") { if let sender = friendRequestSender { acceptFriendRequest(from: sender) } }
            Button("拒否", role: .cancel) {}
        }
    }
    
    private var friendRequestMessage: some View {
        Text("\(friendRequestSender ?? "誰か")からフレンド申請が届きました。")
    }
    
    // MARK: - Lifecycle helpers
    
    private func onAppearSetup() {
        loadBlockedUsers()
        syncTimeOnJoin()
        startGlobalTimer()
        // 自分をスレッド参加者として追加
        addSelfAsParticipant()
        updateOnlineCount()
        startOnlineCountTimer()
    }

    private func addSelfAsParticipant() {
        let myName = UIDevice.current.name
        if let index = multipeerManager.threads.firstIndex(where: { $0.id == thread.id }) {
            let wasAlreadyParticipant = multipeerManager.threads[index].participants.contains(myName)

            if !wasAlreadyParticipant {
                multipeerManager.threads[index].addParticipant(myName)

                // 新規参加時にスターを獲得（同一スレッドへの再参加は対象外）
                let joinedKey = "thread_joined_\(thread.id.uuidString)"
                if !UserDefaults.standard.bool(forKey: joinedKey) {
                    ShopManager.shared.earnStars(amount: 2, reason: .threadJoin)
                    UserDefaults.standard.set(true, forKey: joinedKey)
                }
            }
            // 参加通知を送信（常に送信して他のピアに参加を知らせる）
            multipeerManager.sendThreadJoin(to: thread.id, participantName: myName, isJoining: true)

            // 自分の匿名プロフィールを他の参加者に送信
            if let myProfile = profileManager.myProfile {
                multipeerManager.sendProfile(myProfile)
            }
        }
    }

    private func removeSelfAsParticipant() {
        let myName = UIDevice.current.name
        if let index = multipeerManager.threads.firstIndex(where: { $0.id == thread.id }) {
            multipeerManager.threads[index].removeParticipant(myName)
            // 離脱通知を送信
            multipeerManager.sendThreadJoin(to: thread.id, participantName: myName, isJoining: false)
        }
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
        // スレッドモデルから残り時間を取得（TTL + 延長時間を考慮）
        localRemainingSeconds = latestThread.remainingSeconds
    }
    private func startGlobalTimer() {
        timerCancellable = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect().sink { _ in
            if localRemainingSeconds > 0 { localRemainingSeconds -= 1 }
        }
    }
    private func updateOnlineCount() {
        // スレッド参加者の中で、現在接続しているピアの数をカウント
        let threadParticipants = Set(latestThread.participants)
        let connectedNames = Set(multipeerManager.session.connectedPeers.map { $0.displayName })
        let onlineParticipants = threadParticipants.intersection(connectedNames)
        let count = max(onlineParticipants.count + 1, 1) // +1 は自分自身、最低1人

        if onlineCount != count {
            onlineCount = count
            print("👥 オンライン人数更新: \(count) (参加者: \(threadParticipants.count), 接続中: \(connectedNames.count))")
        }
    }

    private func startOnlineCountTimer() {
        // 3秒ごとにオンライン人数を更新
        Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { _ in
            Task { @MainActor in
                updateOnlineCount()
            }
        }
    }
    private func stopTimers() {
        timerCancellable?.cancel(); queueTimer?.cancel(); voteTimer?.cancel()
    }
    
    // MARK: - Protocol: Send & Parse
    
    private func sendP2PMessage(_ rawContent: String) {
        var contentToSend = rawContent
        let isUserMessage = !rawContent.hasPrefix("[CMD:") && !rawContent.hasPrefix("[SYS:")

        if isUserMessage {
            contentToSend = "[N:\(myDisplayName)] \(rawContent)"

            // ユーザーメッセージ送信時に1スター獲得（CMDやSYSは対象外）
            ShopManager.shared.earnStars(amount: 1, reason: .messageSent)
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
            // 【投票結果の実行同期】コマンドを受信したら全員が実行
            // 自分が送信者の場合はexecuteVoteActionで既に実行済み、他者の送信も無視
            // （各デバイスが独自にendVoteを呼んでexecuteVoteActionを実行するため）
            // 注: 現在は各デバイスがendVote時にexecuteVoteActionを1回だけ実行する設計
            return

            let parts = content.split(separator: ":")
            if parts.count >= 3 {
                let typeStr = String(parts[2]).replacingOccurrences(of: "]", with: "")

                if typeStr == "BOOST" {
                    localRemainingSeconds += 900 // 全員が時間を延長
                    // スレッドの延長時間も更新
                    if let index = multipeerManager.threads.firstIndex(where: { $0.id == thread.id }) {
                        multipeerManager.threads[index].extendTime(by: 900)
                        // 自動保存は停止（会話メニューからのみ保存）
                    }
                } else if typeStr == "ESCALATION" {
                    // スレッドのカテゴリを緊急に変更
                    if let index = multipeerManager.threads.firstIndex(where: { $0.id == thread.id }) {
                        multipeerManager.threads[index].category = .emergency
                        // 自動保存は停止（会話メニューからのみ保存）
                    }
                } else if typeStr == "BAN" && parts.count >= 4 {
                    let target = String(parts[3]).replacingOccurrences(of: "]", with: "")
                    banUser(target)
                    // 参加者リストからも削除
                    if let index = multipeerManager.threads.firstIndex(where: { $0.id == thread.id }) {
                        multipeerManager.threads[index].removeParticipant(target)
                        // 自動保存は停止（会話メニューからのみ保存）
                    }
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

    /// スレッド延長に必要なスター数
    private static let threadExtensionCost: Int = 3

    /// スレッド延長可能かチェック
    private func canExtendThread() -> Bool {
        return ShopManager.shared.canAfford(amount: Self.threadExtensionCost)
    }

    private func startVoteSequence(type: VoteType, target: String? = nil) {
        // スレッド延長投票を開始した人がスターを消費
        if type == .boost {
            guard ShopManager.shared.spendStars(amount: Self.threadExtensionCost, reason: .threadExtension) else {
                alertMessage = "スター不足です（必要: \(Self.threadExtensionCost)⭐️）"
                showAlert = true
                return
            }
        }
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
            
            // 【修正】引数順序を (type, to, user, vote) にし、userを追加
            multipeerManager.sendVoteEvent(
                type: vote.type.rawValue,
                to: thread.id,
                user: myDisplayName,
                vote: agree
            )
            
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

        // 投票が可決された場合、各デバイスが独自に実行
        // （各デバイスがcheckVoteCompletionで投票完了を検知し、それぞれendVoteを呼ぶため）
        if passed {
            executeVoteAction(type: vote.type, target: vote.target)
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            self.showVoteWindow = false; self.currentVote = nil
        }
    }
    
    private func executeVoteAction(type: VoteType, target: String?) {
        if type == .boost {
            localRemainingSeconds += 900
            // スレッドの延長時間を更新
            if let index = multipeerManager.threads.firstIndex(where: { $0.id == thread.id }) {
                multipeerManager.threads[index].extendTime(by: 900)
                // 自動保存は停止（会話メニューからのみ保存）
            }
        } else if type == .escalation {
            // スレッドのカテゴリを緊急に変更（isEmergencyModeは計算プロパティなので自動で反映）
            if let index = multipeerManager.threads.firstIndex(where: { $0.id == thread.id }) {
                multipeerManager.threads[index].category = .emergency
                // 自動保存は停止（会話メニューからのみ保存）
            }
        } else if type == .ban, let tgt = target {
            banUser(tgt)
            // 参加者リストからも削除
            if let index = multipeerManager.threads.firstIndex(where: { $0.id == thread.id }) {
                multipeerManager.threads[index].removeParticipant(tgt)
                // 自動保存は停止（会話メニューからのみ保存）
            }
        }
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
            
            // 【修正】user引数を追加
            multipeerManager.sendTypingState(to: thread.id, isTyping: true, user: myDisplayName)
            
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
            // 【修正】user引数を追加
            multipeerManager.sendTypingState(to: thread.id, isTyping: false, user: myDisplayName)
            
            pendingMessage = nil
            queueTimer?.cancel(); queueTimer = nil
        }
    
    private func triggerRipple(at location: CGPoint) {
        rippleLocation = location
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { if rippleLocation == location { rippleLocation = nil } }
    }

    // MARK: - Media Sending

    private func sendMediaImage(_ image: UIImage) {
        let mediaID = UUID()

        // サムネイル生成
        guard let thumbnailData = MediaManager.shared.generateThumbnail(from: image) else {
            alertMessage = "画像の処理に失敗しました"
            showAlert = true
            selectedImage = nil
            return
        }

        // 元画像を保存
        if let originalData = image.jpegData(compressionQuality: 0.8) {
            _ = StorageManager.shared.saveMediaFile(originalData, mediaID: mediaID, fileExtension: "jpg")
        }

        // P2Pで送信
        multipeerManager.sendMediaMessage(
            threadID: thread.id,
            senderName: myDisplayName,
            mediaType: .image,
            mediaID: mediaID,
            thumbnailData: thumbnailData,
            originalSize: Int(image.size.width * image.size.height * 4),
            width: Int(image.size.width),
            height: Int(image.size.height),
            duration: nil,
            caption: messageText.isEmpty ? "" : messageText
        )

        // リセット
        selectedImage = nil
        messageText = ""

        let impact = UIImpactFeedbackGenerator(style: .medium)
        impact.impactOccurred()
    }

    private func sendMediaVideo(_ url: URL) {
        let mediaID = UUID()

        // サムネイル生成
        guard let thumbnailImage = MediaManager.shared.generateThumbnail(from: url),
              let thumbnailData = MediaManager.shared.generateThumbnail(from: thumbnailImage) else {
            alertMessage = "動画の処理に失敗しました"
            showAlert = true
            selectedVideoURL = nil
            return
        }

        // 動画情報取得
        let duration = MediaManager.shared.getVideoDuration(from: url)
        let dimensions = MediaManager.shared.getVideoDimensions(from: url)
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0

        // 動画をキャッシュに保存
        _ = MediaManager.shared.saveVideoToCache(from: url, mediaID: mediaID)

        // P2Pで送信（Wi-Fiのみ）
        multipeerManager.sendMediaMessage(
            threadID: thread.id,
            senderName: myDisplayName,
            mediaType: .video,
            mediaID: mediaID,
            thumbnailData: thumbnailData,
            originalSize: fileSize,
            width: Int(abs(dimensions?.width ?? 0)),
            height: Int(abs(dimensions?.height ?? 0)),
            duration: duration,
            caption: messageText.isEmpty ? "" : messageText
        )

        // 大容量転送（Wi-Fi経由）
        if let cachedURL = MediaManager.shared.getCachedFileURL(mediaID) {
            multipeerManager.sendResourceMedia(cachedURL, mediaID: mediaID, mediaType: .video, to: nil)
        }

        // リセット
        selectedVideoURL = nil
        messageText = ""

        let impact = UIImpactFeedbackGenerator(style: .medium)
        impact.impactOccurred()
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

    // UserProfileManagerから匿名プロフィールを取得（スレッドは匿名表示）
    private var displayName: String {
        UserProfileManager.shared.getAnonymousDisplayName(for: originalID)
    }

    private var iconEmoji: String {
        UserProfileManager.shared.getAnonymousIconEmoji(for: originalID)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if isMe { Spacer(minLength: 50) }

            if !isMe {
                ZStack {
                    Circle()
                        .fill(LinearGradient(
                            colors: [Color(hue: Double(abs(originalID.hashValue) % 360) / 360.0, saturation: 0.5, brightness: 0.9),
                                     Color(hue: Double(abs(originalID.hashValue) % 360) / 360.0, saturation: 0.7, brightness: 0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: 40, height: 40)
                    Text(iconEmoji)
                        .font(.system(size: 22))
                }
            }

            VStack(alignment: isMe ? .trailing : .leading, spacing: 4) {
                if !isMe {
                    Text(displayName)
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundColor(.white.opacity(0.7))
                }

                LinkedText(content)
                    .font(.system(size: 16))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        isMe
                            ? LinearGradient(colors: [Color(hex: "00D4FF"), Color(hex: "0099CC")], startPoint: .topLeading, endPoint: .bottomTrailing)
                            : LinearGradient(colors: [Color.white.opacity(0.15), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            if isMe {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [Color(hex: "00D4FF"), Color(hex: "0099CC")], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 40, height: 40)
                    Text(iconEmoji)
                        .font(.system(size: 22))
                }
            }

            if !isMe { Spacer(minLength: 50) }
        }
    }
}

// MARK: - LinkedText（ハイパーリンク対応テキスト）

struct LinkedText: View {
    let text: String
    @Environment(\.openURL) private var openURL

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(attributedString)
            .environment(\.openURL, OpenURLAction { url in
                openURL(url)
                return .handled
            })
    }

    private var attributedString: AttributedString {
        var result = AttributedString(text)
        result.foregroundColor = .white

        // URL検出パターン
        let urlPattern = #"https?://[^\s<>\"\']+"#
        guard let regex = try? NSRegularExpression(pattern: urlPattern, options: []) else {
            return result
        }

        let nsRange = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, options: [], range: nsRange)

        for match in matches {
            guard let range = Range(match.range, in: text) else { continue }
            let urlString = String(text[range])
            guard let url = URL(string: urlString) else { continue }

            if let attrRange = Range(range, in: result) {
                result[attrRange].link = url
                result[attrRange].foregroundColor = .cyan
                result[attrRange].underlineStyle = .single
            }
        }

        return result
    }
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 6: (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: Double(a) / 255)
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
    let title: String
    let onlineCount: Int
    let offlineCount: Int
    let remainingTime: String
    let isEmergency: Bool
    let isConnected: Bool
    let onBack: () -> Void
    let onMenu: () -> Void
    var isAnonymous: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                // 戻るボタン（Liquid Glass）
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(
                            ZStack {
                                Circle()
                                    .fill(.ultraThinMaterial)
                                Circle()
                                    .fill(Color.white.opacity(0.05))
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.15), Color.clear],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                Circle()
                                    .stroke(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.3), Color.white.opacity(0.1)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 0.5
                                    )
                            }
                        )
                }
                .shadow(color: Color.black.opacity(0.1), radius: 4, x: 0, y: 2)

                // タイトルエリア
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if isAnonymous {
                            Image(systemName: "theatermasks.fill")
                                .font(.caption)
                                .foregroundColor(.yellow)
                        }
                        Text(title)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(isEmergency ? .red : .white)
                            .lineLimit(1)
                    }

                    HStack(spacing: 12) {
                        // 接続状態
                        HStack(spacing: 4) {
                            Circle()
                                .fill(isConnected ? Color.green : Color.red)
                                .frame(width: 8, height: 8)
                                .shadow(color: isConnected ? .green.opacity(0.5) : .red.opacity(0.5), radius: 4)
                            Text(isConnected ? "接続中" : "オフライン")
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.7))
                        }

                        // 参加者数
                        HStack(spacing: 4) {
                            Image(systemName: "person.2.fill")
                                .font(.caption2)
                            Text("\(onlineCount)")
                                .fontWeight(.medium)
                        }
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.7))

                        // 残り時間
                        HStack(spacing: 4) {
                            Image(systemName: "timer")
                                .font(.caption2)
                            Text(remainingTime)
                                .fontWeight(.medium)
                                .monospacedDigit()
                        }
                        .font(.caption2)
                        .foregroundColor(isEmergency ? .red : .white.opacity(0.7))
                    }
                }

                Spacer()

                // メニューボタン（Liquid Glass）
                Button(action: onMenu) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(
                            ZStack {
                                Circle()
                                    .fill(.ultraThinMaterial)
                                Circle()
                                    .fill(Color.white.opacity(0.05))
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.15), Color.clear],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                Circle()
                                    .stroke(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.3), Color.white.opacity(0.1)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 0.5
                                    )
                            }
                        )
                }
                .shadow(color: Color.black.opacity(0.1), radius: 4, x: 0, y: 2)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .padding(.top, 48)
            .background(
                LinearGradient(
                    colors: [Color.black.opacity(0.6), Color.black.opacity(0.3), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }
}

struct CockpitInputBar: View {
    @Binding var text: String
    var isAnonymous: Bool
    var currentName: String
    let onQueue: () -> Void
    let onBoost: () -> Void
    let onSummon: () -> Void

    var isTyping: Bool { !text.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            // 入力エリア
            HStack(spacing: 12) {
                // テキストフィールド
                HStack(spacing: 12) {
                    TextField(isAnonymous ? "匿名で送信..." : "メッセージを入力...", text: $text)
                        .font(.system(size: 16))
                        .foregroundColor(.white)
                        .submitLabel(.send)
                        .onSubmit(onQueue)

                    // 送信ボタン
                    Button(action: onQueue) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(
                                isTyping
                                    ? LinearGradient(colors: [Color(hex: "00D4FF"), Color(hex: "0099CC")], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    : LinearGradient(colors: [Color.gray.opacity(0.5), Color.gray.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                    }
                    .disabled(!isTyping)
                    .scaleEffect(isTyping ? 1.0 : 0.9)
                    .animation(.spring(response: 0.3), value: isTyping)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                Color.black.opacity(0.4)
                    .background(.ultraThinMaterial)
            )
        }
    }
}

// メディア添付機能付きの入力バー
struct CockpitInputBarWithMedia: View {
    @Binding var text: String
    var isAnonymous: Bool
    var currentName: String
    var hasMediaAttachment: Bool
    let onQueue: () -> Void
    let onBoost: () -> Void
    let onSummon: () -> Void
    let onMediaPicker: () -> Void
    var onTypingChanged: ((Bool) -> Void)? = nil

    var isTyping: Bool { !text.isEmpty || hasMediaAttachment }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                // メディア添付ボタン
                Button(action: onMediaPicker) {
                    Image(systemName: hasMediaAttachment ? "photo.fill" : "photo.on.rectangle")
                        .font(.system(size: 20))
                        .foregroundColor(hasMediaAttachment ? Color(hex: "00D4FF") : .white.opacity(0.6))
                        .frame(width: 44, height: 44)
                        .background(
                            Circle()
                                .fill(hasMediaAttachment ? Color(hex: "00D4FF").opacity(0.15) : Color.white.opacity(0.05))
                        )
                }

                // テキストフィールド
                HStack(spacing: 12) {
                    TextField(isAnonymous ? "匿名で送信..." : "メッセージを入力...", text: $text)
                        .font(.system(size: 16))
                        .foregroundColor(.white)
                        .submitLabel(.send)
                        .onSubmit(onQueue)
                        .onChange(of: text) { _, newValue in
                            onTypingChanged?(!newValue.isEmpty)
                        }

                    // 送信ボタン
                    Button(action: onQueue) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(
                                isTyping
                                    ? LinearGradient(colors: [Color(hex: "00D4FF"), Color(hex: "0099CC")], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    : LinearGradient(colors: [Color.gray.opacity(0.5), Color.gray.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                    }
                    .disabled(!isTyping)
                    .scaleEffect(isTyping ? 1.0 : 0.9)
                    .animation(.spring(response: 0.3), value: isTyping)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .padding(.bottom, 20) // セーフエリア用の余白
            .background(Color.clear) // 透明背景
        }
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
                Section(header: Text("オンライン (\(onlineUsers.count))")) {
                    ForEach(onlineUsers, id: \.self) { deviceName in
                        ParticipantRow(deviceName: deviceName, isOnline: true, friendManager: friendManager, onAdd: onAddFriend, onBan: onBanUser)
                    }
                }
                Section(header: Text("オフライン (\(offlineUsers.count))")) {
                    ForEach(offlineUsers, id: \.self) { deviceName in
                        ParticipantRow(deviceName: deviceName, isOnline: false, friendManager: friendManager, onAdd: onAddFriend, onBan: onBanUser)
                    }
                }
            }.navigationTitle("参加者").toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる"){ dismiss() } } }
        }
    }
}

struct ParticipantRow: View {
    let deviceName: String
    let isOnline: Bool
    let friendManager: FriendManager
    let onAdd: (String) -> Void
    let onBan: (String) -> Void

    // 匿名表示名とアイコンを取得（スレッドは匿名表示）
    private var displayName: String {
        UserProfileManager.shared.getAnonymousDisplayName(for: deviceName)
    }
    private var iconEmoji: String {
        UserProfileManager.shared.getAnonymousIconEmoji(for: deviceName)
    }

    var body: some View {
        HStack(spacing: 12) {
            // アイコン
            ZStack {
                Circle()
                    .fill(isOnline ? Color.green.opacity(0.2) : Color.gray.opacity(0.2))
                    .frame(width: 36, height: 36)
                Text(iconEmoji)
                    .font(.system(size: 18))
            }
            // 匿名表示名
            VStack(alignment: .leading, spacing: 2) {
                Text(displayName)
                    .font(.subheadline)
                    .fontWeight(.medium)
                if isOnline {
                    Text("オンライン")
                        .font(.caption2)
                        .foregroundColor(.green)
                }
            }
            Spacer()
            if friendManager.isFriend(deviceName) {
                Text("フレンド")
                    .font(.caption)
                    .foregroundColor(.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(8)
            } else {
                Button("申請") { onAdd(deviceName) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Menu {
                Button("追放", role: .destructive) { onBan(deviceName) }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct BubblesOverlay: View { var body: some View { Color.clear } }
struct RippleEffect: View { let location: CGPoint; var body: some View { Color.clear } }

extension Notification.Name {
    static let voteEvent = Notification.Name("voteEvent")
}

