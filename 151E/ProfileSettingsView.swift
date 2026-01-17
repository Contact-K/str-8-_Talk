import SwiftUI

enum ProfileType: String, CaseIterable {
    case friend = "フレンド"
    case anonymous = "匿名"

    var description: String {
        switch self {
        case .friend: return "フレンドリストやダイレクトチャットで表示"
        case .anonymous: return "匿名スレッドで表示"
        }
    }

    var icon: String {
        switch self {
        case .friend: return "person.2.fill"
        case .anonymous: return "theatermasks.fill"
        }
    }

    var color: Color {
        switch self {
        case .friend: return .green
        case .anonymous: return .purple
        }
    }
}

struct ProfileSettingsView: View {
    @ObservedObject var profileManager = UserProfileManager.shared
    @Environment(\.dismiss) private var dismiss
    var multipeerManager: MultipeerManager?

    @State private var selectedProfileType: ProfileType = .friend

    // フレンドプロフィール
    @State private var friendDisplayName: String = ""
    @State private var friendEmoji: String = ""

    // 匿名プロフィール
    @State private var anonymousDisplayName: String = ""
    @State private var anonymousEmoji: String = ""

    private let columns = [GridItem(.adaptive(minimum: 50), spacing: 8)]
    @ObservedObject var shopManager = ShopManager.shared

    private var emojis: [String] {
        // 基本絵文字 + 購入済みパックの絵文字
        var allEmojis = profileManager.availableEmojis
        allEmojis.append(contentsOf: shopManager.allUnlockedEmojis)
        return allEmojis
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.08, green: 0.10, blue: 0.18)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 24) {
                        // プロフィールタイプ選択
                        ProfileTypePicker(selectedType: $selectedProfileType)
                            .padding(.horizontal)

                        // プレビュー
                        ProfilePreview(
                            emoji: currentEmoji,
                            name: currentName,
                            type: selectedProfileType
                        )
                        .padding(.vertical, 10)

                        // 表示名入力
                        VStack(alignment: .leading, spacing: 8) {
                            Text("表示名")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white.opacity(0.7))

                            TextField("あなたの名前を入力", text: currentNameBinding)
                                .font(.body)
                                .foregroundColor(.white)
                                .padding()
                                .background(Color.white.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .padding(.horizontal)

                        // 絵文字選択
                        VStack(alignment: .leading, spacing: 12) {
                            Text("アイコン")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white.opacity(0.7))
                                .padding(.horizontal)

                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(emojis, id: \.self) { emoji in
                                    Button(action: {
                                        setCurrentEmoji(emoji)
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }) {
                                        Text(emoji)
                                            .font(.system(size: 32))
                                            .frame(width: 50, height: 50)
                                            .background(
                                                Circle()
                                                    .fill(currentEmoji == emoji ? selectedProfileType.color.opacity(0.4) : Color.white.opacity(0.1))
                                            )
                                            .overlay(
                                                Circle()
                                                    .stroke(currentEmoji == emoji ? selectedProfileType.color : Color.clear, lineWidth: 2)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal)
                        }

                        // 説明
                        VStack(spacing: 8) {
                            HStack {
                                Image(systemName: selectedProfileType.icon)
                                    .foregroundColor(selectedProfileType.color)
                                Text(selectedProfileType.description)
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.6))
                            }

                            Text("プロフィールは近くのユーザーに共有されます")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.5))
                        }
                        .multilineTextAlignment(.center)
                        .padding(.top, 8)

                        Spacer(minLength: 40)
                    }
                    .padding(.top, 20)
                }
            }
            .navigationTitle("プロフィール設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(red: 0.08, green: 0.10, blue: 0.18), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                        .foregroundColor(.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveProfile()
                        dismiss()
                    }
                    .foregroundColor(.blue)
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                loadProfiles()
            }
        }
    }

    // MARK: - Computed Properties

    private var currentName: String {
        switch selectedProfileType {
        case .friend: return friendDisplayName.isEmpty ? "名前を入力" : friendDisplayName
        case .anonymous: return anonymousDisplayName.isEmpty ? "名前を入力" : anonymousDisplayName
        }
    }

    private var currentEmoji: String {
        switch selectedProfileType {
        case .friend: return friendEmoji.isEmpty ? "😀" : friendEmoji
        case .anonymous: return anonymousEmoji.isEmpty ? "🎭" : anonymousEmoji
        }
    }

    private var currentNameBinding: Binding<String> {
        switch selectedProfileType {
        case .friend: return $friendDisplayName
        case .anonymous: return $anonymousDisplayName
        }
    }

    private func setCurrentEmoji(_ emoji: String) {
        switch selectedProfileType {
        case .friend: friendEmoji = emoji
        case .anonymous: anonymousEmoji = emoji
        }
    }

    // MARK: - Functions

    private func loadProfiles() {
        // フレンドプロフィール
        if let myProfile = profileManager.myProfile {
            friendDisplayName = myProfile.displayName
            friendEmoji = myProfile.iconEmoji
            // 匿名プロフィール
            anonymousDisplayName = myProfile.anonymousDisplayName ?? profileManager.myAnonymousDisplayName
            anonymousEmoji = myProfile.anonymousIconEmoji ?? profileManager.myAnonymousIconEmoji
        } else {
            friendDisplayName = UIDevice.current.name
            friendEmoji = "😀"
            anonymousDisplayName = profileManager.myAnonymousDisplayName
            anonymousEmoji = profileManager.myAnonymousIconEmoji
        }
    }

    private func saveProfile() {
        // フレンドプロフィールを保存
        profileManager.updateMyProfile(
            displayName: friendDisplayName,
            iconEmoji: friendEmoji,
            multipeerManager: multipeerManager
        )
        // 匿名プロフィールを保存
        profileManager.updateMyAnonymousProfile(
            displayName: anonymousDisplayName,
            iconEmoji: anonymousEmoji,
            multipeerManager: multipeerManager
        )
    }
}

// MARK: - Supporting Views

struct ProfileTypePicker: View {
    @Binding var selectedType: ProfileType

    var body: some View {
        HStack(spacing: 12) {
            ForEach(ProfileType.allCases, id: \.self) { type in
                Button(action: {
                    withAnimation(.spring(response: 0.3)) {
                        selectedType = type
                    }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: type.icon)
                            .font(.subheadline)
                        Text(type.rawValue)
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundColor(selectedType == type ? .white : .white.opacity(0.6))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(selectedType == type ? type.color.opacity(0.4) : Color.white.opacity(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(selectedType == type ? type.color : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ProfilePreview: View {
    let emoji: String
    let name: String
    let type: ProfileType
    var showFrame: Bool = false

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                // プロフィール枠（購入済みの場合）
                if showFrame && ShopManager.shared.hasProfileFrame {
                    ProfileFrameView(size: 110)
                }

                Circle()
                    .fill(type.color.opacity(0.3))
                    .frame(width: 100, height: 100)
                Text(emoji)
                    .font(.system(size: 50))

                // タイプバッジ
                VStack {
                    HStack {
                        Spacer()
                        Image(systemName: type.icon)
                            .font(.caption)
                            .foregroundColor(.white)
                            .padding(6)
                            .background(type.color)
                            .clipShape(Circle())
                    }
                    Spacer()
                }
                .frame(width: 100, height: 100)
            }

            Text(name)
                .font(.title2.bold())
                .foregroundColor(.white)

            Text(type == .friend ? "フレンドでの表示名" : "スレッドでの表示名")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
        }
    }
}

// MARK: - プロフィール枠

struct ProfileFrameView: View {
    let size: CGFloat
    @State private var rotation: Double = 0

    var body: some View {
        ZStack {
            // 外側の光るリング
            Circle()
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [
                            Color.yellow.opacity(0.8),
                            Color.orange.opacity(0.6),
                            Color.yellow.opacity(0.8),
                            Color.white.opacity(0.9),
                            Color.yellow.opacity(0.8)
                        ]),
                        center: .center,
                        startAngle: .degrees(rotation),
                        endAngle: .degrees(rotation + 360)
                    ),
                    lineWidth: 4
                )
                .frame(width: size, height: size)

            // 内側のグロー
            Circle()
                .stroke(Color.yellow.opacity(0.3), lineWidth: 8)
                .blur(radius: 4)
                .frame(width: size - 4, height: size - 4)
        }
        .onAppear {
            withAnimation(.linear(duration: 3).repeatForever(autoreverses: false)) {
                rotation = 360
            }
        }
    }
}

#Preview {
    ProfileSettingsView()
}
