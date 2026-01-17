import SwiftUI

struct FriendDetailView: View {
    let friend: Friend
    @ObservedObject var friendManager = FriendManager.shared
    var multipeerManager: MultipeerManager?
    @ObservedObject var profileManager = UserProfileManager.shared
    @State private var showMyProfileSettings = false
    @Environment(\.dismiss) var dismiss
    
    init(friend: Friend, multipeerManager: MultipeerManager? = nil) {
        self.friend = friend
        self.multipeerManager = multipeerManager
    }
    
    var body: some View {
        List {
            Section {
                VStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(Color.green.opacity(0.2))
                            .frame(width: 100, height: 100)
                        
                        Text(profileManager.getIconEmoji(for: friend.deviceName))
                            .font(.system(size: 50))
                        
                        if friend.isNearby {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 24, height: 24)
                                .overlay(Circle().stroke(Color(UIColor.systemBackground), lineWidth: 2))
                                .offset(x: 35, y: 35)
                        }
                    }
                    
                    VStack(spacing: 4) {
                        Text(friend.deviceName)
                            .font(.title2)
                            .bold()
                        
                        // 修正: publicKeyDataはOptionalではないので if let は使わない
                        Text(friend.publicKeyData.base64EncodedString().prefix(16) + "...")
                             .font(.caption)
                             .monospaced()
                             .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            
            Section {
                Button(action: { showMyProfileSettings = true }) {
                    Label("プロフィール設定", systemImage: "person.circle")
                }
            }
        }
        .navigationTitle("友達の詳細")
        .sheet(isPresented: $showMyProfileSettings) {
            ProfileSettingsView(multipeerManager: multipeerManager)
        }
    }
}

// ContentViewで使用されているオーバレイView
struct IncomingCallsOverlay: View {
    @ObservedObject var friendManager = FriendManager.shared
    
    var body: some View {
        if !friendManager.incomingCalls.isEmpty {
            VStack {
                Text("着信中...")
                    .padding()
                    .background(Color.black.opacity(0.8))
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // タップで閉じる簡易実装
            .onTapGesture {
                friendManager.incomingCalls.removeAll()
            }
        }
    }
}
