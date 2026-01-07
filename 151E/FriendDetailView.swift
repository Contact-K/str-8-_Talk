import SwiftUI

struct FriendDetailView: View {
    let friend: Friend
    @ObservedObject var friendManager = FriendManager.shared
    @ObservedObject var multipeerManager: MultipeerManager?
    @ObservedObject var profileManager = UserProfileManager.shared
    @State private var showCallOptions = false
    @State private var callMessage = ""
    @State private var editedNotes = ""
    @State private var isFavorite = false
    @State private var showMyProfileSettings = false
    @Environment(\.dismiss) var dismiss
    
    init(friend: Friend, multipeerManager: MultipeerManager? = nil) {
        self.friend = friend
        self.multipeerManager = multipeerManager
    }
    
    var body: some View {
        List {
            // プロフィールセクション
            Section {
                VStack(spacing: 16) {
                    // アバター
                    ZStack {
                        Circle()
                            .fill(trustColor.opacity(0.2))
                            .frame(width: 100, height: 100)
                        
                        Text(profileManager.getIconEmoji(for: friend.deviceName))
                            .font(.system(size: 50))
                        
                        if friend.isNearby {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white, lineWidth: 3)
                                )
                                .offset(x: 35, y: -35)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    
                    Text(profileManager.getDisplayName(for: friend.deviceName))
                        .font(.title2)
                        .fontWeight(.bold)
                    
                    Text(friend.deviceName)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    // ステータス
                    if friend.isNearby {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 8, height: 8)
                            Text("近くにいます")
                                .font(.caption)
                                .foregroundColor(.green)
                        }
                    } else {
                        Text("最終接触: \(friend.lastSeenDate, style: .relative)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 8)
            }
            
            // 信頼度セクション
            Section("信頼度") {
                HStack {
                    Image(systemName: friend.trustLevel.icon)
                        .foregroundColor(trustColor)
                    Text(friend.trustLevel.rawValue)
                    Spacer()
                    Text("\(friend.trustScore) / 100")
                        .font(.system(.title3, design: .rounded))
                        .fontWeight(.bold)
                        .foregroundColor(trustColor)
                }
                
                ProgressView(value: Double(friend.trustScore), total: 100)
                    .tint(trustColor)
            }
            
            // 統計セクション
            Section("統計") {
                HStack {
                    Label("総インタラクション", systemImage: "arrow.left.arrow.right")
                    Spacer()
                    Text("\(friend.totalInteractions)")
                        .foregroundColor(.secondary)
                }
                
                HStack {
                    Label("検証済みメッセージ", systemImage: "checkmark.seal.fill")
                        .foregroundColor(.green)
                    Spacer()
                    Text("\(friend.verifiedMessages)")
                        .foregroundColor(.green)
                }
                
                HStack {
                    Label("未検証メッセージ", systemImage: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Spacer()
                    Text("\(friend.unverifiedMessages)")
                        .foregroundColor(.orange)
                }
            }
            
            // アクションセクション
            Section("アクション") {
                Button(action: { showMyProfileSettings = true }) {
                    Label("自分のプロフィールを編集", systemImage: "person.circle.fill")
                }
                
                Toggle(isOn: $isFavorite) {
                    Label("お気に入り", systemImage: "star.fill")
                }
                .tint(.yellow)
                .onChange(of: isFavorite) { oldValue, newValue in
                    var updatedFriend = friend
                    updatedFriend.isFavorite = newValue
                    friendManager.updateFriend(updatedFriend)
                }
                
                if friend.isNearby {
                    Button(action: {
                        showCallOptions = true
                    }) {
                        Label("近接呼び出し", systemImage: "phone.fill")
                    }
                    .confirmationDialog("呼び出し方法を選択", isPresented: $showCallOptions) {
                        Button("静音呼び出し") {
                            friendManager.sendProximityCall(to: friend.id, message: callMessage, type: .silent, via: multipeerManager)
                        }
                        Button("テキスト呼び出し") {
                            friendManager.sendProximityCall(to: friend.id, message: callMessage, type: .text, via: multipeerManager)
                        }
                        Button("キャンセル", role: .cancel) { }
                    }
                }
            }
            
            // メモセクション
            Section("メモ") {
                TextField("メモを入力", text: $editedNotes, axis: .vertical)
                    .lineLimit(3...10)
                    .onSubmit {
                        var updatedFriend = friend
                        updatedFriend.notes = editedNotes
                        friendManager.updateFriend(updatedFriend)
                    }
            }
            
            // 公開鍵セクション
            Section("公開鍵") {
                Text(friend.publicKeyString)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.blue)
                    .textSelection(.enabled)
                
                Button(action: {
                    let shareString = friendManager.shareFriend(friend)
                    UIPasteboard.general.string = shareString
                }) {
                    Label("公開鍵をコピー", systemImage: "doc.on.doc")
                }
            }
            
            // 共有セクション
            Section("共有") {
                Button(action: {
                    let shareString = friendManager.shareFriend(friend)
                    let activityVC = UIActivityViewController(
                        activityItems: [shareString],
                        applicationActivities: nil
                    )
                    if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                       let rootVC = windowScene.windows.first?.rootViewController {
                        rootVC.present(activityVC, animated: true)
                    }
                }) {
                    Label("フレンド情報を共有", systemImage: "square.and.arrow.up")
                }
            }
            
            // 削除・ブロックセクション
            Section {
                Button(role: .destructive, action: {
                    friendManager.removeFriend(friend.id)
                    dismiss()
                }) {
                    Label("フレンドを削除", systemImage: "person.fill.xmark")
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                
                Button(role: .destructive, action: {
                    friendManager.blockFriend(friend.deviceName)
                    dismiss()
                }) {
                    Label("ブロック", systemImage: "hand.raised.fill")
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        }
        .navigationTitle("フレンド詳細")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            isFavorite = friend.isFavorite
            editedNotes = friend.notes
        }
        .sheet(isPresented: $showMyProfileSettings) {
            ProfileSettingsView()
        }
    }
    
    private var trustColor: Color {
        switch friend.trustLevel {
        case .high: return .green
        case .medium: return .blue
        case .low: return .orange
        case .untrusted: return .red
        }
    }
}

// MARK: - Proximity Call Alert View

struct ProximityCallAlertView: View {
    let call: ProximityCall
    @ObservedObject var friendManager = FriendManager.shared
    
    var body: some View {
        VStack(spacing: 20) {
            // アイコン
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.2))
                    .frame(width: 100, height: 100)
                
                Image(systemName: callIcon)
                    .foregroundColor(.blue)
                    .font(.system(size: 50))
            }
            
            // 呼び出し元
            VStack(spacing: 8) {
                Text("近接呼び出し")
                    .font(.headline)
                    .foregroundColor(.secondary)
                
                Text(call.callerDeviceName)
                    .font(.title)
                    .fontWeight(.bold)
            }
            
            // メッセージ
            if !call.message.isEmpty {
                Text(call.message)
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                    .background(Color(.systemGray6))
                    .cornerRadius(12)
            }
            
            // タイプ
            HStack {
                Image(systemName: callIcon)
                Text(call.callType.rawValue)
            }
            .font(.caption)
            .foregroundColor(.secondary)
            
            // アクションボタン
            HStack(spacing: 16) {
                Button(action: {
                    friendManager.dismissCall(call)
                }) {
                    Label("拒否", systemImage: "xmark.circle.fill")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color(.systemGray5))
                        .foregroundColor(.red)
                        .cornerRadius(12)
                }
                
                Button(action: {
                    friendManager.answerCall(call)
                }) {
                    Label("応答", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                }
            }
        }
        .padding(24)
        .background(Color(.systemBackground))
        .cornerRadius(20)
        .shadow(radius: 20)
        .padding(40)
    }
    
    private var callIcon: String {
        switch call.callType {
        case .voice: return "phone.fill"
        case .text: return "message.fill"
        case .silent: return "bell.fill"
        }
    }
}

// MARK: - Incoming Calls Overlay

struct IncomingCallsOverlay: View {
    @ObservedObject var friendManager = FriendManager.shared
    
    var body: some View {
        ZStack {
            if let call = friendManager.incomingCalls.first {
                Color.black.opacity(0.4)
                    .edgesIgnoringSafeArea(.all)
                    .onTapGesture {
                        // 背景タップで拒否
                        friendManager.dismissCall(call)
                    }
                
                ProximityCallAlertView(call: call)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(), value: friendManager.incomingCalls.count)
    }
}

#Preview("Friend Detail") {
    NavigationStack {
        FriendDetailView(
            friend: Friend(
                id: UUID(),
                deviceName: "テストユーザー",
                publicKeyData: Data(),
                trustScore: 75,
                addedDate: Date(),
                lastSeenDate: Date(),
                notes: "テストメモ",
                isFavorite: true,
                isNearby: true,
                totalInteractions: 50,
                verifiedMessages: 45,
                unverifiedMessages: 5
            )
        )
    }
}

#Preview("Proximity Call") {
    ProximityCallAlertView(
        call: ProximityCall(
            callerDeviceName: "友達のiPhone",
            callerPublicKey: Data(),
            message: "今どこ？",
            callType: .silent
        )
    )
}
