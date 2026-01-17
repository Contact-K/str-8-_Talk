import SwiftUI
import AVKit

// MARK: - Media Bubble Row

struct MediaBubbleRow: View {
    let message: Message
    let isMe: Bool
    var onTapMedia: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isMe {
                Spacer(minLength: 60)
            }

            if !isMe {
                // Avatar for other users
                VStack(spacing: 2) {
                    Text(AnonymousAvatar.getIcon(for: message.senderID))
                        .font(.system(size: 24))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(.white.opacity(0.8)))
                    Text(message.senderID.prefix(4))
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.7))
                }
            }

            VStack(alignment: isMe ? .trailing : .leading, spacing: 4) {
                // Media content
                Button(action: onTapMedia) {
                    mediaThumbnail
                }
                .buttonStyle(PlainButtonStyle())

                // Caption if present
                if !message.content.isEmpty && message.content != "[MEDIA]" {
                    Text(message.content)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.8))
                        .padding(.horizontal, 8)
                }

                // Timestamp
                Text(formatTimestamp(message.timestamp))
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.5))
            }

            if !isMe {
                Spacer(minLength: 60)
            }
        }
    }

    @ViewBuilder
    private var mediaThumbnail: some View {
        ZStack {
            if let thumbnailData = message.thumbnailData,
               let uiImage = UIImage(data: thumbnailData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(
                        width: thumbnailWidth,
                        height: thumbnailHeight
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                // Placeholder
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.gray.opacity(0.3))
                    .frame(width: 200, height: 150)
                    .overlay(
                        ProgressView()
                            .tint(.white)
                    )
            }

            // Video play indicator
            if message.isVideoMessage {
                VStack {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 44))
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.5), radius: 4)

                    if let duration = message.formattedDuration {
                        Text(duration)
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.black.opacity(0.6)))
                    }
                }
            }

            // Download indicator for large files
            if let size = message.originalMediaSize, size > 200_000 {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        if let formattedSize = message.formattedMediaSize {
                            Text(formattedSize)
                                .font(.caption2)
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.black.opacity(0.6)))
                        }
                    }
                    .padding(8)
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isMe ? Color.cyan.opacity(0.5) : Color.white.opacity(0.2), lineWidth: 2)
        )
        .shadow(color: Color.black.opacity(0.2), radius: 4, x: 0, y: 2)
    }

    private var thumbnailWidth: CGFloat {
        guard let width = message.mediaWidth, let height = message.mediaHeight else {
            return 200
        }
        let aspectRatio = CGFloat(width) / CGFloat(height)
        let maxWidth: CGFloat = 200
        let maxHeight: CGFloat = 250

        if aspectRatio > 1 {
            return min(maxWidth, maxHeight * aspectRatio)
        } else {
            return min(maxWidth, maxHeight * aspectRatio)
        }
    }

    private var thumbnailHeight: CGFloat {
        guard let width = message.mediaWidth, let height = message.mediaHeight else {
            return 150
        }
        let aspectRatio = CGFloat(width) / CGFloat(height)
        let maxWidth: CGFloat = 200
        let maxHeight: CGFloat = 250

        if aspectRatio > 1 {
            return min(maxHeight, maxWidth / aspectRatio)
        } else {
            return min(maxHeight, maxWidth / aspectRatio)
        }
    }

    private func formatTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - Full Screen Media Viewer

struct FullScreenMediaViewer: View {
    let message: Message
    @Binding var isPresented: Bool
    @State private var fullImage: UIImage?
    @State private var isLoading = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if message.isVideoMessage {
                MediaVideoPlayerView(mediaID: message.mediaID)
            } else {
                imageView
            }

            // Close button
            VStack {
                HStack {
                    Spacer()
                    Button {
                        isPresented = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 28))
                            .foregroundColor(.white)
                            .shadow(radius: 4)
                    }
                    .padding()
                }
                Spacer()
            }

            // Loading indicator
            if isLoading {
                ProgressView()
                    .scaleEffect(1.5)
                    .tint(.white)
            }
        }
        .onAppear {
            loadFullImage()
        }
    }

    @ViewBuilder
    private var imageView: some View {
        if let image = fullImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .ignoresSafeArea()
        } else if let thumbnailData = message.thumbnailData,
                  let thumbnail = UIImage(data: thumbnailData) {
            Image(uiImage: thumbnail)
                .resizable()
                .scaledToFit()
                .ignoresSafeArea()
                .blur(radius: 10)
        }
    }

    private func loadFullImage() {
        guard let mediaID = message.mediaID else { return }

        isLoading = true

        Task {
            // Try to load from cache first
            if let data = MediaManager.shared.loadFromCache(mediaID),
               let image = UIImage(data: data) {
                await MainActor.run {
                    self.fullImage = image
                    self.isLoading = false
                }
            } else if let data = StorageManager.shared.loadMediaFile(mediaID),
                      let image = UIImage(data: data) {
                await MainActor.run {
                    self.fullImage = image
                    self.isLoading = false
                }
            } else {
                // Use thumbnail as fallback
                if let thumbnailData = message.thumbnailData,
                   let thumbnail = UIImage(data: thumbnailData) {
                    await MainActor.run {
                        self.fullImage = thumbnail
                        self.isLoading = false
                    }
                }
            }
        }
    }
}

// MARK: - Media Video Player View

struct MediaVideoPlayerView: View {
    let mediaID: UUID?
    @State private var player: AVPlayer?
    @State private var isLoading = true

    var body: some View {
        ZStack {
            if let player = player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            } else {
                Color.black
                if isLoading {
                    ProgressView()
                        .scaleEffect(1.5)
                        .tint(.white)
                }
            }
        }
        .onAppear {
            loadVideo()
        }
        .onDisappear {
            player?.pause()
        }
    }

    private func loadVideo() {
        guard let mediaID = mediaID else {
            isLoading = false
            return
        }

        Task {
            // Try to get video URL from cache or storage
            if let url = MediaManager.shared.getCachedFileURL(mediaID) {
                await MainActor.run {
                    self.player = AVPlayer(url: url)
                    self.player?.play()
                    self.isLoading = false
                }
            } else if let url = StorageManager.shared.getMediaFileURL(mediaID) {
                await MainActor.run {
                    self.player = AVPlayer(url: url)
                    self.player?.play()
                    self.isLoading = false
                }
            } else {
                await MainActor.run {
                    self.isLoading = false
                }
            }
        }
    }
}

// MARK: - Media Progress Overlay

struct MediaProgressOverlay: View {
    let progress: Double
    var label: String = "送信中..."

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.3), lineWidth: 4)
                    .frame(width: 50, height: 50)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Color.cyan, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: 50, height: 50)
                    .rotationEffect(.degrees(-90))

                Text("\(Int(progress * 100))%")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(.white)
            }

            Text(label)
                .font(.caption)
                .foregroundColor(.white.opacity(0.8))
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.black.opacity(0.7))
        )
    }
}

// MARK: - Image Bubble Row (Simple version for images only)

struct ImageBubbleRow: View {
    let imageData: Data?
    let isMe: Bool
    var caption: String = ""
    var onTap: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isMe { Spacer(minLength: 60) }

            VStack(alignment: isMe ? .trailing : .leading, spacing: 4) {
                Button(action: onTap) {
                    if let data = imageData, let uiImage = UIImage(data: data) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: 200, maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(isMe ? Color.cyan.opacity(0.5) : Color.white.opacity(0.2), lineWidth: 2)
                            )
                    } else {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color.gray.opacity(0.3))
                            .frame(width: 150, height: 150)
                            .overlay(
                                Image(systemName: "photo")
                                    .font(.system(size: 32))
                                    .foregroundColor(.white.opacity(0.5))
                            )
                    }
                }
                .buttonStyle(PlainButtonStyle())

                if !caption.isEmpty {
                    Text(caption)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.8))
                }
            }

            if !isMe { Spacer(minLength: 60) }
        }
        .shadow(color: Color.black.opacity(0.2), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Video Bubble Row

struct VideoBubbleRow: View {
    let thumbnailData: Data?
    let duration: TimeInterval?
    let isMe: Bool
    var onTap: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isMe { Spacer(minLength: 60) }

            Button(action: onTap) {
                ZStack {
                    if let data = thumbnailData, let uiImage = UIImage(data: data) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: 200, maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    } else {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color.gray.opacity(0.3))
                            .frame(width: 200, height: 150)
                    }

                    // Play button overlay
                    VStack(spacing: 8) {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 44))
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.5), radius: 4)

                        if let duration = duration {
                            Text(formatDuration(duration))
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.black.opacity(0.6)))
                        }
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(isMe ? Color.cyan.opacity(0.5) : Color.white.opacity(0.2), lineWidth: 2)
                )
            }
            .buttonStyle(PlainButtonStyle())

            if !isMe { Spacer(minLength: 60) }
        }
        .shadow(color: Color.black.opacity(0.2), radius: 4, x: 0, y: 2)
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}
