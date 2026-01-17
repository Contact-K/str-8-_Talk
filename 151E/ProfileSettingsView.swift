import SwiftUI

class MultipeerManager: ObservableObject {
    // Placeholder implementation for preview and compilation
}

class UserProfileManager: ObservableObject {
    static let shared = UserProfileManager()
    
    @Published var myProfile: UserProfile? = UserProfile(displayName: "User", iconEmoji: "😀")
    
    var availableEmojis: [String] = ["😀", "😇", "🥳", "😎", "🤖", "🐱‍👤", "🌟", "🍎", "⚽️", "🎵"]
    
    func updateMyProfile(displayName: String? = nil, iconEmoji: String? = nil, multipeerManager: MultipeerManager) {
        var newDisplayName = myProfile?.displayName ?? ""
        var newIconEmoji = myProfile?.iconEmoji ?? ""
        if let displayName = displayName {
            newDisplayName = displayName
        }
        if let iconEmoji = iconEmoji {
            newIconEmoji = iconEmoji
        }
        myProfile = UserProfile(displayName: newDisplayName, iconEmoji: newIconEmoji)
        // Placeholder: Normally notify multipeerManager of updates here
    }
    
    struct UserProfile {
        var displayName: String
        var iconEmoji: String
    }
}

struct ProfileSettingsView: View {
    @ObservedObject var multipeerManager: MultipeerManager
    @ObservedObject private var profileManager = UserProfileManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var displayName: String = ""
    @State private var selectedEmoji: String = ""

    private let columns = [GridItem(.adaptive(minimum: 44), spacing: 8)]

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("表示名")) {
                    TextField("あなたの名前", text: $displayName)
                        .onChange(of: displayName) { _, newValue in
                            profileManager.updateMyProfile(displayName: newValue, multipeerManager: multipeerManager)
                        }
                }

                Section(header: Text("アイコン絵文字")) {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(profileManager.availableEmojis, id: \.self) { emoji in
                                Button(action: {
                                    selectedEmoji = emoji
                                    profileManager.updateMyProfile(iconEmoji: emoji, multipeerManager: multipeerManager)
                                }) {
                                    Text(emoji)
                                        .font(.system(size: 24))
                                        .frame(width: 44, height: 44)
                                        .background(selectedEmoji == emoji ? Color.blue.opacity(0.2) : Color.clear)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section(footer: Text("変更は近くの参加者に共有されます")) {
                    EmptyView()
                }
            }
            .navigationTitle("プロフィール設定")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる") { dismiss() }
                }
            }
            .onAppear {
                let my = profileManager.myProfile
                displayName = my?.displayName ?? displayName
                selectedEmoji = my?.iconEmoji ?? selectedEmoji
            }
        }
    }
}

#Preview {
    ProfileSettingsView(multipeerManager: MultipeerManager())
}
