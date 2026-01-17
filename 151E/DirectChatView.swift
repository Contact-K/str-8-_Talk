import SwiftUI
import MultipeerConnectivity
import Combine

// MARK: - LinkedText for Hyperlinks

struct DirectLinkedText: View {
    let text: String
    let textColor: Color
    @Environment(\.openURL) private var openURL

    init(_ text: String, textColor: Color = .white) {
        self.text = text
        self.textColor = textColor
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
        result.foregroundColor = textColor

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

// MARK: - Direct Chat Models

struct DirectMessage: Codable, Identifiable, Equatable {
    let id: UUID
    let chatID: UUID
    let senderDeviceName: String
    let content: String
    let timestamp: Date
    // メディア添付
    var mediaType: MediaType?
    var mediaID: UUID?
    var thumbnailData: Data?
    var originalSize: Int?
    var mediaWidth: Int?
    var mediaHeight: Int?
    var mediaDuration: TimeInterval?

    var hasMedia: Bool {
        mediaType != nil && mediaID != nil
    }

    init(chatID: UUID, senderDeviceName: String, content: String) {
        self.id = UUID()
        self.chatID = chatID
        self.senderDeviceName = senderDeviceName
        self.content = content
        self.timestamp = Date()
    }

    init(
        chatID: UUID,
        senderDeviceName: String,
        content: String,
        mediaType: MediaType?,
        mediaID: UUID?,
        thumbnailData: Data?,
        originalSize: Int?,
        width: Int?,
        height: Int?,
        duration: TimeInterval?
    ) {
        self.id = UUID()
        self.chatID = chatID
        self.senderDeviceName = senderDeviceName
        self.content = content
        self.timestamp = Date()
        self.mediaType = mediaType
        self.mediaID = mediaID
        self.thumbnailData = thumbnailData
        self.originalSize = originalSize
        self.mediaWidth = width
        self.mediaHeight = height
        self.mediaDuration = duration
    }
}

struct DirectChat: Codable, Identifiable, Equatable {
    let id: UUID
    let participantDeviceNames: [String]
    var messages: [DirectMessage]
    let createdAt: Date
    var lastUpdate: Date

    init(participants: [String]) {
        // 参加者名から決定論的にChatIDを生成（両端末で同じIDになる）
        let sortedParticipants = participants.sorted()
        let combined = sortedParticipants.joined(separator: ":")
        self.id = DirectChat.generateDeterministicID(from: combined)
        self.participantDeviceNames = sortedParticipants
        self.messages = []
        self.createdAt = Date()
        self.lastUpdate = Date()
    }

    /// 参加者名から決定論的なUUIDを生成
    static func generateDeterministicID(from string: String) -> UUID {
        // ハッシュ値から安定したUUIDを生成
        let hash = string.utf8.reduce(0) { (result, char) in
            result &+ Int(char) &* 31
        }
        let hashAbs = abs(hash)
        // ハッシュ値を16進数文字列に変換してUUID形式に整形
        let hex = String(format: "%08x", UInt32(truncatingIfNeeded: hashAbs))
        let uuidString = "\(hex)-0000-4000-8000-000000000000"
        return UUID(uuidString: uuidString) ?? UUID()
    }

    mutating func addMessage(_ message: DirectMessage) {
        messages.append(message)
        lastUpdate = Date()
    }

    func otherParticipant(myName: String) -> String {
        participantDeviceNames.first { $0 != myName } ?? "Unknown"
    }
}

// MARK: - Direct Chat Manager

@MainActor
final class DirectChatManager: ObservableObject {
    static let shared = DirectChatManager()

    private var cancellables = Set<AnyCancellable>()

    @Published var activeChats: [DirectChat] = []
    @Published var currentChatID: UUID?

    private init() {}

    func getOrCreateChat(with deviceName: String) -> DirectChat {
        let myName = UIDevice.current.name
        let participants = [myName, deviceName].sorted()

        // 既存のチャットを探す
        if let existing = activeChats.first(where: { $0.participantDeviceNames == participants }) {
            return existing
        }

        // 新規作成
        let chat = DirectChat(participants: participants)
        activeChats.append(chat)
        return chat
    }

    func addMessage(to chatID: UUID, content: String) {
        guard let index = activeChats.firstIndex(where: { $0.id == chatID }) else { return }

        let message = DirectMessage(
            chatID: chatID,
            senderDeviceName: UIDevice.current.name,
            content: content
        )
        activeChats[index].addMessage(message)
    }

    func addMediaMessage(
        to chatID: UUID,
        content: String,
        mediaType: MediaType,
        mediaID: UUID,
        thumbnailData: Data?,
        originalSize: Int,
        width: Int,
        height: Int,
        duration: TimeInterval?
    ) {
        guard let index = activeChats.firstIndex(where: { $0.id == chatID }) else { return }

        let message = DirectMessage(
            chatID: chatID,
            senderDeviceName: UIDevice.current.name,
            content: content,
            mediaType: mediaType,
            mediaID: mediaID,
            thumbnailData: thumbnailData,
            originalSize: originalSize,
            width: width,
            height: height,
            duration: duration
        )
        activeChats[index].addMessage(message)
    }

    func receiveMessage(_ message: DirectMessage) {
        // チャットが存在しない場合は自動作成
        if activeChats.firstIndex(where: { $0.id == message.chatID }) == nil {
            print("📝 チャットを自動作成: \(message.senderDeviceName)")
            let _ = getOrCreateChat(with: message.senderDeviceName)
        }

        guard let index = activeChats.firstIndex(where: { $0.id == message.chatID }) else {
            print("⚠️ チャットが見つかりません: \(message.chatID)")
            return
        }

        // 重複チェック
        guard !activeChats[index].messages.contains(where: { $0.id == message.id }) else { return }

        activeChats[index].addMessage(message)
        print("📥 ダイレクトメッセージ受信: \(message.content)")

        // 通知を送信（チャット画面が閉じている場合のため）
        NotificationCenter.default.post(
            name: Notification.Name("DirectMessageReceived"),
            object: nil,
            userInfo: ["message": message]
        )
    }

    func closeChat(_ chatID: UUID) {
        activeChats.removeAll { $0.id == chatID }
        if currentChatID == chatID {
            currentChatID = nil
        }
    }
}

// MARK: - Direct Chat View（スレッド形式）

struct DirectChatView: View {
    let chat: DirectChat
    @ObservedObject var multipeerManager: MultipeerManager
    @StateObject private var chatManager = DirectChatManager.shared
    @ObservedObject var profileManager = UserProfileManager.shared
    @Environment(\.dismiss) var dismiss

    @State private var messageText = ""
    @State private var isTyping = false

    // メディア関連
    @State private var selectedImage: UIImage? = nil
    @State private var selectedVideoURL: URL? = nil
    @State private var showMediaPicker = false
    @State private var showFullScreenMedia = false
    @State private var selectedMediaMessage: DirectMessage? = nil
    @State private var alertMessage: String? = nil
    @State private var showAlert = false

    private var currentChat: DirectChat {
        chatManager.activeChats.first { $0.id == chat.id } ?? chat
    }

    private var otherParticipant: String {
        currentChat.otherParticipant(myName: UIDevice.current.name)
    }

    private var isOnline: Bool {
        multipeerManager.connectedPeers.contains { $0.displayName == otherParticipant }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // 背景（スレッド風）
            DirectChatBackground()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // ヘッダー
                DirectChatHeader(
                    participantName: otherParticipant,
                    isOnline: isOnline,
                    onClose: { dismiss() }
                )

                // メッセージリスト（スレッド形式）
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            Color.clear.frame(height: 20)
                            ForEach(currentChat.messages) { message in
                                if message.hasMedia {
                                    DirectMediaBubble(
                                        message: message,
                                        isMe: message.senderDeviceName == UIDevice.current.name,
                                        onTapMedia: {
                                            selectedMediaMessage = message
                                            showFullScreenMedia = true
                                        }
                                    )
                                    .id(message.id)
                                } else {
                                    DirectThreadBubble(
                                        message: message,
                                        isMe: message.senderDeviceName == UIDevice.current.name
                                    )
                                    .id(message.id)
                                }
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 100)
                    }
                    .onChange(of: currentChat.messages.count) { _, _ in
                        if let lastMessage = currentChat.messages.last {
                            withAnimation {
                                proxy.scrollTo(lastMessage.id, anchor: .bottom)
                            }
                        }
                    }
                }

                Spacer()
            }

            // 入力バー
            DirectChatInputBarWithMedia(
                text: $messageText,
                isTyping: $isTyping,
                onSend: sendMessage,
                onMediaTap: { showMediaPicker = true }
            )
        }
        .onAppear {
            chatManager.currentChatID = chat.id
        }
        .onDisappear {
            chatManager.currentChatID = nil
        }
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
                DirectMediaFullScreenViewer(message: message, isPresented: $showFullScreenMedia)
            }
        }
        .alert("通知", isPresented: $showAlert) {
            Button("OK") {}
        } message: {
            Text(alertMessage ?? "")
        }
        .onChange(of: selectedImage) { _, newImage in
            if let image = newImage {
                sendMediaImage(image)
            }
        }
        .onChange(of: selectedVideoURL) { _, newURL in
            if let url = newURL {
                sendMediaVideo(url)
            }
        }
    }

    private func sendMessage() {
        guard !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let content = messageText
        messageText = ""

        // ローカルに追加
        chatManager.addMessage(to: chat.id, content: content)

        // P2Pで送信
        if let lastMessage = chatManager.activeChats.first(where: { $0.id == chat.id })?.messages.last {
            multipeerManager.sendDirectMessage(lastMessage, to: otherParticipant)
        }

        // 触覚フィードバック
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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

        let caption = messageText.isEmpty ? "" : messageText

        // ローカルに追加
        chatManager.addMediaMessage(
            to: chat.id,
            content: caption,
            mediaType: .image,
            mediaID: mediaID,
            thumbnailData: thumbnailData,
            originalSize: Int(image.size.width * image.size.height * 4),
            width: Int(image.size.width),
            height: Int(image.size.height),
            duration: nil
        )

        // P2Pで送信
        if let lastMessage = chatManager.activeChats.first(where: { $0.id == chat.id })?.messages.last {
            multipeerManager.sendDirectMessage(lastMessage, to: otherParticipant)
        }

        // リセット
        selectedImage = nil
        messageText = ""

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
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

        let caption = messageText.isEmpty ? "" : messageText

        // ローカルに追加
        chatManager.addMediaMessage(
            to: chat.id,
            content: caption,
            mediaType: .video,
            mediaID: mediaID,
            thumbnailData: thumbnailData,
            originalSize: fileSize,
            width: Int(abs(dimensions?.width ?? 0)),
            height: Int(abs(dimensions?.height ?? 0)),
            duration: duration
        )

        // P2Pで送信
        if let lastMessage = chatManager.activeChats.first(where: { $0.id == chat.id })?.messages.last {
            multipeerManager.sendDirectMessage(lastMessage, to: otherParticipant)
        }

        // 大容量転送（Wi-Fi経由）- 対象フレンドのピアを取得
        if let cachedURL = MediaManager.shared.getCachedFileURL(mediaID) {
            let targetPeers = multipeerManager.session.connectedPeers.filter { $0.displayName == otherParticipant }
            if !targetPeers.isEmpty {
                multipeerManager.sendResourceMedia(cachedURL, mediaID: mediaID, mediaType: .video, to: targetPeers)
            }
        }

        // リセット
        selectedVideoURL = nil
        messageText = ""

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}

// MARK: - 背景（水槽風）

struct DirectChatBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.12, blue: 0.25),
                    Color(red: 0.02, green: 0.08, blue: 0.18),
                    Color(red: 0.01, green: 0.05, blue: 0.12)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // 泡のエフェクト
            GeometryReader { geo in
                ForEach(0..<6, id: \.self) { i in
                    Circle()
                        .fill(Color.white.opacity(0.05))
                        .frame(width: CGFloat.random(in: 20...60))
                        .offset(
                            x: CGFloat.random(in: 0...geo.size.width),
                            y: CGFloat.random(in: 0...geo.size.height)
                        )
                }
            }
        }
    }
}

// MARK: - スレッド形式バブル

struct DirectThreadBubble: View {
    let message: DirectMessage
    let isMe: Bool
    @ObservedObject var profileManager = UserProfileManager.shared

    private var displayName: String {
        profileManager.getDisplayName(for: message.senderDeviceName)
    }

    private var iconEmoji: String {
        profileManager.getIconEmoji(for: message.senderDeviceName)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if !isMe {
                // アイコン
                ZStack {
                    Circle()
                        .fill(Color.blue.opacity(0.3))
                        .frame(width: 40, height: 40)
                    Text(iconEmoji)
                        .font(.title3)
                }
            }

            VStack(alignment: isMe ? .trailing : .leading, spacing: 4) {
                // 名前とタイムスタンプ
                HStack(spacing: 8) {
                    if !isMe {
                        Text(displayName)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.cyan)
                    }
                    Text(message.timestamp, style: .time)
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.4))
                }

                // メッセージ内容
                DirectLinkedText(message.content)
                    .font(.body)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(isMe ? Color.blue.opacity(0.6) : Color.white.opacity(0.1))
                    )
            }

            if isMe {
                // 自分のアイコン
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.3))
                        .frame(width: 40, height: 40)
                    Text(iconEmoji)
                        .font(.title3)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: isMe ? .trailing : .leading)
    }
}

// MARK: - Chat Header

struct DirectChatHeader: View {
    let participantName: String
    let isOnline: Bool
    let onClose: () -> Void
    @ObservedObject var profileManager = UserProfileManager.shared

    private var displayName: String {
        profileManager.getDisplayName(for: participantName)
    }

    private var iconEmoji: String {
        profileManager.getIconEmoji(for: participantName)
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                Image(systemName: "chevron.left")
                    .font(.title3)
                    .foregroundColor(.white)
            }

            // アイコン
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.3))
                    .frame(width: 44, height: 44)
                Text(iconEmoji)
                    .font(.title2)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(displayName)
                    .font(.headline)
                    .foregroundColor(.white)

                HStack(spacing: 4) {
                    Circle()
                        .fill(isOnline ? Color.green : Color.gray)
                        .frame(width: 8, height: 8)
                    Text(isOnline ? "オンライン" : "オフライン")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
            }

            Spacer()
        }
        .padding()
        .background(Color(red: 0.1, green: 0.12, blue: 0.22))
    }
}

// MARK: - Input Bar

struct DirectChatInputBar: View {
    @Binding var text: String
    @Binding var isTyping: Bool
    let onSend: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            TextField("メッセージを入力", text: $text)
                .font(.body)
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .focused($isFocused)
                .onChange(of: text) { _, newValue in
                    isTyping = !newValue.isEmpty
                }

            Button(action: onSend) {
                Image(systemName: "paperplane.fill")
                    .font(.title3)
                    .foregroundColor(.white)
                    .padding(12)
                    .background(text.isEmpty ? Color.gray : Color.blue)
                    .clipShape(Circle())
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(red: 0.1, green: 0.12, blue: 0.22))
    }
}

// MARK: - Input Bar with Media Button

struct DirectChatInputBarWithMedia: View {
    @Binding var text: String
    @Binding var isTyping: Bool
    let onSend: () -> Void
    let onMediaTap: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            // メディアボタン
            Button(action: onMediaTap) {
                Image(systemName: "photo.on.rectangle")
                    .font(.title3)
                    .foregroundColor(.white.opacity(0.7))
                    .padding(8)
            }

            TextField("メッセージを入力", text: $text)
                .font(.body)
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .focused($isFocused)
                .onChange(of: text) { _, newValue in
                    isTyping = !newValue.isEmpty
                }

            Button(action: onSend) {
                Image(systemName: "paperplane.fill")
                    .font(.title3)
                    .foregroundColor(.white)
                    .padding(12)
                    .background(text.isEmpty ? Color.gray : Color.blue)
                    .clipShape(Circle())
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(red: 0.1, green: 0.12, blue: 0.22))
    }
}

// MARK: - Direct Media Bubble

struct DirectMediaBubble: View {
    let message: DirectMessage
    let isMe: Bool
    let onTapMedia: () -> Void
    @ObservedObject var profileManager = UserProfileManager.shared

    private var displayName: String {
        profileManager.getDisplayName(for: message.senderDeviceName)
    }

    private var iconEmoji: String {
        profileManager.getIconEmoji(for: message.senderDeviceName)
    }

    private var thumbnailImage: UIImage? {
        guard let data = message.thumbnailData else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if !isMe {
                ZStack {
                    Circle()
                        .fill(Color.blue.opacity(0.3))
                        .frame(width: 40, height: 40)
                    Text(iconEmoji)
                        .font(.title3)
                }
            }

            VStack(alignment: isMe ? .trailing : .leading, spacing: 4) {
                HStack(spacing: 8) {
                    if !isMe {
                        Text(displayName)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.cyan)
                    }
                    Text(message.timestamp, style: .time)
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.4))
                }

                // メディアサムネイル
                Button(action: onTapMedia) {
                    ZStack {
                        if let image = thumbnailImage {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(maxWidth: 200, maxHeight: 200)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        } else {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.white.opacity(0.1))
                                .frame(width: 200, height: 150)
                                .overlay(
                                    ProgressView()
                                        .tint(.white)
                                )
                        }

                        // 動画の場合は再生ボタン
                        if message.mediaType == .video {
                            Circle()
                                .fill(Color.black.opacity(0.5))
                                .frame(width: 50, height: 50)
                                .overlay(
                                    Image(systemName: "play.fill")
                                        .font(.title2)
                                        .foregroundColor(.white)
                                )
                        }
                    }
                }

                // キャプション
                if !message.content.isEmpty {
                    DirectLinkedText(message.content)
                        .font(.body)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 16)
                                .fill(isMe ? Color.blue.opacity(0.6) : Color.white.opacity(0.1))
                        )
                }
            }

            if isMe {
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.3))
                        .frame(width: 40, height: 40)
                    Text(iconEmoji)
                        .font(.title3)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: isMe ? .trailing : .leading)
    }
}

// MARK: - Full Screen Media Viewer for Direct Chat

struct DirectMediaFullScreenViewer: View {
    let message: DirectMessage
    @Binding var isPresented: Bool
    @State private var scale: CGFloat = 1.0

    private var displayImage: UIImage? {
        // サムネイルからフル画像を取得試行
        if let mediaID = message.mediaID,
           let data = StorageManager.shared.loadMediaFile(mediaID),
           let image = UIImage(data: data) {
            return image
        }
        // フォールバック：サムネイル
        if let data = message.thumbnailData {
            return UIImage(data: data)
        }
        return nil
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if message.mediaType == .video, let mediaID = message.mediaID,
               let url = MediaManager.shared.getCachedFileURL(mediaID) {
                // 動画プレイヤー
                DirectVideoPlayerView(url: url)
            } else if let image = displayImage {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(scale)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                scale = value
                            }
                            .onEnded { _ in
                                withAnimation {
                                    scale = max(1.0, min(scale, 3.0))
                                }
                            }
                    )
            } else {
                ProgressView()
                    .tint(.white)
            }

            // 閉じるボタン
            VStack {
                HStack {
                    Spacer()
                    Button(action: { isPresented = false }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .foregroundColor(.white)
                            .padding()
                    }
                }
                Spacer()
            }
        }
    }
}

// MARK: - Direct Video Player View

struct DirectVideoPlayerView: View {
    let url: URL

    var body: some View {
        // AVPlayerを使用した動画再生（簡易版）
        // 本来はAVPlayerViewControllerを使用
        VStack {
            Text("動画再生")
                .font(.headline)
                .foregroundColor(.white)
            Text(url.lastPathComponent)
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
        }
    }
}

// MARK: - Incoming Call Overlay (Improved)

struct ImprovedIncomingCallOverlay: View {
    @ObservedObject var friendManager = FriendManager.shared
    @ObservedObject var multipeerManager: MultipeerManager
    @ObservedObject var profileManager = UserProfileManager.shared
    @StateObject private var chatManager = DirectChatManager.shared
    @State private var showChat = false
    @State private var targetChat: DirectChat?

    var body: some View {
        ZStack {
            if let call = friendManager.incomingCalls.first {
                Color.black.opacity(0.7)
                    .ignoresSafeArea()

                VStack(spacing: 24) {
                    // 発信者情報
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.green.opacity(0.3))
                                .frame(width: 100, height: 100)

                            Text(profileManager.getIconEmoji(for: call.callerDeviceName))
                                .font(.system(size: 50))
                        }
                        .overlay(
                            Circle()
                                .stroke(Color.green, lineWidth: 3)
                                .scaleEffect(1.2)
                                .opacity(0.5)
                        )

                        Text(profileManager.getDisplayName(for: call.callerDeviceName))
                            .font(.title2.bold())
                            .foregroundColor(.white)

                        Text("からの呼び出し")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.7))

                        if !call.message.isEmpty {
                            Text("\"\(call.message)\"")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.6))
                                .italic()
                        }
                    }

                    // ボタン
                    HStack(spacing: 40) {
                        // 拒否
                        Button(action: {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            friendManager.dismissCall(call, via: multipeerManager)
                        }) {
                            VStack(spacing: 8) {
                                ZStack {
                                    Circle()
                                        .fill(Color.red)
                                        .frame(width: 64, height: 64)
                                    Image(systemName: "xmark")
                                        .font(.title2.bold())
                                        .foregroundColor(.white)
                                }
                                Text("拒否")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.7))
                            }
                        }

                        // 応答
                        Button(action: {
                            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                            friendManager.answerCall(call, via: multipeerManager)
                            // チャットを開始
                            let chat = chatManager.getOrCreateChat(with: call.callerDeviceName)
                            targetChat = chat
                            showChat = true
                        }) {
                            VStack(spacing: 8) {
                                ZStack {
                                    Circle()
                                        .fill(Color.green)
                                        .frame(width: 64, height: 64)
                                    Image(systemName: "checkmark")
                                        .font(.title2.bold())
                                        .foregroundColor(.white)
                                }
                                Text("応答")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.7))
                            }
                        }
                    }
                }
                .padding(32)
                .background(
                    RoundedRectangle(cornerRadius: 32)
                        .fill(Color(red: 0.12, green: 0.14, blue: 0.22))
                )
                .padding(24)
            }
        }
        .fullScreenCover(isPresented: $showChat) {
            if let chat = targetChat {
                NavigationStack {
                    DirectChatView(chat: chat, multipeerManager: multipeerManager)
                }
            }
        }
    }
}

// MARK: - Preview

#Preview {
    DirectChatView(
        chat: DirectChat(participants: ["Device1", "Device2"]),
        multipeerManager: MultipeerManager()
    )
}
