import SwiftUI
import MultipeerConnectivity
import Combine

// MARK: - フレンドリストビュー（近接呼び出し対応）

struct FriendListView: View {
    @ObservedObject var friendManager = FriendManager.shared
    @ObservedObject var multipeerManager: MultipeerManager
    @ObservedObject var profileManager = UserProfileManager.shared
    @State private var showAddFriend = false
    @State private var showCallSheet = false
    @State private var selectedFriend: Friend?
    @State private var searchText = ""
    @State private var selectedStatus: FriendStatus = .all
    @State private var showFilter = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                // 背景
                FriendListBackground()
                    .ignoresSafeArea()
                
                VStack(spacing: 0) {
                    // 検索バー
                    SearchBar(text: $searchText, showFilter: $showFilter)
                    
                    ScrollView {
                        VStack(spacing: 20) {
                            // フィルター表示
                            if showFilter {
                                FilterChips(selectedStatus: $selectedStatus)
                            }
                            
                            // 検索結果またはフィルター結果
                            let displayedFriends = getDisplayedFriends()
                            
                            // 近くにいるフレンド（呼び出し可能）
                            let nearby = displayedFriends.filter { $0.isNearby }
                            if !nearby.isEmpty {
                                NearbyFriendsSection(
                                    friends: nearby,
                                    onCall: { friend in
                                        selectedFriend = friend
                                        showCallSheet = true
                                    }
                                )
                            }
                            
                            // フレンドリクエスト
                            if !friendManager.pendingRequests.isEmpty {
                                FriendRequestsSection(requests: friendManager.pendingRequests)
                            }
                            
                            // お気に入りフレンド
                            let favorites = displayedFriends.filter { $0.isFavorite && !$0.isNearby }
                            if !favorites.isEmpty {
                                FavoriteSection(friends: favorites, multipeerManager: multipeerManager)
                            }
                            
                            // すべてのフレンド
                            let others = displayedFriends.filter { !$0.isFavorite && !$0.isNearby }
                            AllFriendsSection(
                                friends: others,
                                multipeerManager: multipeerManager,
                                onDelete: { friend in
                                    friendManager.removeFriend(friend.id)
                                }
                            )
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("")
            .navigationBarHidden(true)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showAddFriend = true }) {
                        Image(systemName: "person.badge.plus")
                            .foregroundColor(.white)
                    }
                }
            }
            .sheet(isPresented: $showAddFriend) {
                AddFriendView(multipeerManager: multipeerManager)
            }
            .sheet(isPresented: $showCallSheet) {
                if let friend = selectedFriend {
                    NearbyCallSheet(friend: friend, multipeerManager: multipeerManager)
                        .presentationDetents([.medium])
                }
            }
            .onAppear {
                let nearbyNames = multipeerManager.connectedPeers.map { $0.displayName }
                friendManager.updateNearbyStatus(nearbyDevices: nearbyNames)
            }
        }
    }
    
    private var nearbyFriends: [Friend] {
        friendManager.friends.filter { $0.isNearby }
    }
    
    private var favoriteFriends: [Friend] {
        friendManager.friends.filter { $0.isFavorite && !$0.isNearby }
    }
    
    private var otherFriends: [Friend] {
        friendManager.friends.filter { !$0.isFavorite && !$0.isNearby }
    }
    
    private func getDisplayedFriends() -> [Friend] {
        var result = friendManager.filterFriends(by: selectedStatus)
        
        if !searchText.isEmpty {
            let searched = friendManager.searchFriends(query: searchText)
            let searchedIDs = Set(searched.map { $0.id })
            result = result.filter { searchedIDs.contains($0.id) }
        }
        
        return result
    }
}

// MARK: - 検索バー

struct SearchBar: View {
    @Binding var text: String
    @Binding var showFilter: Bool
    
    var body: some View {
        HStack(spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.white.opacity(0.6))
                TextField("フレンドを検索", text: $text)
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            
            Button(action: { showFilter.toggle() }) {
                Image(systemName: showFilter ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .foregroundColor(.white)
                    .font(.title3)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(red: 0.08, green: 0.10, blue: 0.20))
    }
}

// MARK: - フィルターチップ

struct FilterChips: View {
    @Binding var selectedStatus: FriendStatus
    
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(FriendStatus.allCases, id: \.self) { status in
                    Button(action: { selectedStatus = status }) {
                        HStack(spacing: 6) {
                            Image(systemName: status.icon)
                            Text(status.rawValue)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundColor(selectedStatus == status ? .white : .white.opacity(0.7))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(selectedStatus == status ? Color.blue : Color.white.opacity(0.1))
                        .clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - 背景

struct FriendListBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.08, green: 0.10, blue: 0.20),
                Color(red: 0.05, green: 0.08, blue: 0.18),
                Color(red: 0.03, green: 0.05, blue: 0.12)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// MARK: - 近くにいるフレンドセクション

struct NearbyFriendsSection: View {
    let friends: [Friend]
    let onCall: (Friend) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // ヘッダー
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("フレンド")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 8, height: 8)
                        Text("近くにいる \(friends.count)人")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }
                Spacer()
            }
            
            // 近くのフレンドカード
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(friends) { friend in
                        NearbyFriendCard(friend: friend, onCall: { onCall(friend) })
                    }
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(Color.green.opacity(0.3), lineWidth: 1)
                )
        )
    }
}

struct NearbyFriendCard: View {
    let friend: Friend
    let onCall: () -> Void
    @ObservedObject var profileManager = UserProfileManager.shared
    @State private var isPulsing = false
    
    var body: some View {
        VStack(spacing: 12) {
            // アバター（パルスアニメーション付き）
            ZStack {
                Circle()
                    .stroke(Color.green.opacity(0.3), lineWidth: 2)
                    .frame(width: 80, height: 80)
                    .scaleEffect(isPulsing ? 1.2 : 1.0)
                    .opacity(isPulsing ? 0 : 1)
                
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [trustColor.opacity(0.8), trustColor.opacity(0.5)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 64, height: 64)
                
                Text(profileManager.getIconEmoji(for: friend.deviceName))
                    .font(.system(size: 32))
                
                // オンラインバッジ
                Circle()
                    .fill(Color.green)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(Color.black, lineWidth: 2))
                    .offset(x: 24, y: 24)
            }
            
            // 名前
            VStack(spacing: 2) {
                Text(profileManager.getDisplayName(for: friend.deviceName))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(friend.deviceName)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
            }
            
            // 信頼レベル
            HStack(spacing: 4) {
                Image(systemName: friend.trustLevel.icon)
                    .font(.caption2)
                Text("\(friend.trustScore)")
                    .font(.caption2.weight(.bold))
            }
            .foregroundColor(trustColor)
            
            // 呼び出しボタン
            Button(action: onCall) {
                HStack(spacing: 4) {
                    Image(systemName: "hand.wave.fill")
                        .font(.caption)
                    Text("呼ぶ")
                        .font(.caption.weight(.semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.blue)
                .clipShape(Capsule())
            }
        }
        .padding()
        .frame(width: 140)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .onAppear {
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: false)) {
                isPulsing = true
            }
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

// MARK: - 近接呼び出しシート

struct NearbyCallSheet: View {
    let friend: Friend
    @ObservedObject var multipeerManager: MultipeerManager
    @ObservedObject var friendManager = FriendManager.shared
    @Environment(\.dismiss) var dismiss
    @State private var isCalling = false
    @State private var callSent = false
    
    var body: some View {
        VStack(spacing: 24) {
            // ヘッダー
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.blue.opacity(0.2))
                        .frame(width: 100, height: 100)
                    
                    Image(systemName: "hand.wave.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.blue)
                        .rotationEffect(.degrees(isCalling ? 20 : -20))
                        .animation(.easeInOut(duration: 0.3).repeatForever(autoreverses: true), value: isCalling)
                }
                
                Text(friend.deviceName)
                    .font(.title2.bold())
                    .foregroundColor(.white)
                
                Text("を呼び出す")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.7))
            }
            
            // 説明
            VStack(spacing: 8) {
                Text("静音リクエストを送信")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
                Text("相手にはハプティクスとバッジのみで通知されます")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
            }
            
            // 呼び出しボタン
            if callSent {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("リクエスト送信済み")
                        .foregroundColor(.green)
                }
                .padding()
            } else {
                Button(action: sendCall) {
                    HStack {
                        Image(systemName: "hand.wave.fill")
                        Text("長押しで呼び出す")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5)
                        .onChanged { _ in isCalling = true }
                        .onEnded { _ in sendCall() }
                )
            }
            
            Spacer()
        }
        .padding(24)
        .background(Color(red: 0.1, green: 0.1, blue: 0.15).ignoresSafeArea())
    }
    
    private func sendCall() {
        // 触覚フィードバック
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
        
        isCalling = false
        callSent = true
        
        // 近接呼び出しを送信
        friendManager.sendProximityCall(
            to: friend.id,
            message: "近くにいます",
            type: .silent,
            via: multipeerManager
        )
        
        // 2秒後に閉じる
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            dismiss()
        }
    }
}

// MARK: - フレンドリクエストセクション

struct FriendRequestsSection: View {
    let requests: [FriendRequest]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "person.badge.plus")
                    .foregroundColor(.orange)
                Text("フレンドリクエスト")
                    .font(.headline)
                    .foregroundColor(.white)
                Spacer()
                Text("\(requests.count)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.orange)
                    .clipShape(Capsule())
            }
            
            ForEach(requests) { request in
                FriendRequestCard(request: request)
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(Color.white.opacity(0.05))
        )
    }
}

struct FriendRequestCard: View {
    let request: FriendRequest
    @ObservedObject var friendManager = FriendManager.shared
    @ObservedObject var profileManager = UserProfileManager.shared
    
    var body: some View {
        HStack(spacing: 12) {
            // アバター
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.3))
                    .frame(width: 50, height: 50)
                Text(profileManager.getIconEmoji(for: request.senderDeviceName))
                    .font(.system(size: 24))
            }
            
            // 情報
            VStack(alignment: .leading, spacing: 4) {
                Text(profileManager.getDisplayName(for: request.senderDeviceName))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text(request.senderDeviceName)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.5))
                Text(request.timestamp, style: .relative)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.5))
            }
            
            Spacer()
            
            // アクションボタン
            HStack(spacing: 8) {
                Button(action: { friendManager.acceptFriendRequest(request) }) {
                    Image(systemName: "checkmark")
                        .foregroundColor(.white)
                        .padding(10)
                        .background(Color.green)
                        .clipShape(Circle())
                }
                
                Button(action: { friendManager.rejectFriendRequest(request) }) {
                    Image(systemName: "xmark")
                        .foregroundColor(.white)
                        .padding(10)
                        .background(Color.red.opacity(0.8))
                        .clipShape(Circle())
                }
            }
        }
        .padding()
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - お気に入りセクション

struct FavoriteSection: View {
    let friends: [Friend]
    let multipeerManager: MultipeerManager
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "star.fill")
                    .foregroundColor(.yellow)
                Text("お気に入り")
                    .font(.headline)
                    .foregroundColor(.white)
            }
            
            ForEach(friends) { friend in
                NavigationLink(destination: FriendDetailView(friend: friend, multipeerManager: multipeerManager)) {
                    FriendRowCard(friend: friend, isNearby: false)
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(Color.white.opacity(0.05))
        )
    }
}

// MARK: - すべてのフレンドセクション

struct AllFriendsSection: View {
    let friends: [Friend]
    let multipeerManager: MultipeerManager
    let onDelete: (Friend) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "person.2.fill")
                    .foregroundColor(.blue)
                Text("すべてのフレンド")
                    .font(.headline)
                    .foregroundColor(.white)
                Spacer()
                Text("\(friends.count)人")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.5))
            }
            
            if friends.isEmpty {
                Text("フレンドがいません")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.5))
                    .padding()
            } else {
                ForEach(friends) { friend in
                    NavigationLink(destination: FriendDetailView(friend: friend, multipeerManager: multipeerManager)) {
                        FriendRowCard(friend: friend, isNearby: false)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            onDelete(friend)
                        } label: {
                            Label("削除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(Color.white.opacity(0.05))
        )
    }
}

struct FriendRowCard: View {
    let friend: Friend
    let isNearby: Bool
    @ObservedObject var profileManager = UserProfileManager.shared
    
    var body: some View {
        HStack(spacing: 12) {
            // アバター
            ZStack {
                Circle()
                    .fill(trustColor.opacity(0.3))
                    .frame(width: 50, height: 50)
                
                Text(profileManager.getIconEmoji(for: friend.deviceName))
                    .font(.system(size: 24))
                
                if isNearby {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Color.black, lineWidth: 2))
                        .offset(x: 18, y: -18)
                }
            }
            
            // 情報
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(profileManager.getDisplayName(for: friend.deviceName))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    
                    if friend.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundColor(.yellow)
                    }
                }
                
                Text(friend.deviceName)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.6))
                
                HStack(spacing: 6) {
                    Image(systemName: friend.trustLevel.icon)
                        .font(.caption2)
                    Text(friend.trustLevel.rawValue)
                        .font(.caption)
                }
                .foregroundColor(trustColor)
            }
            
            Spacer()
            
            // 信頼スコア
            VStack(spacing: 2) {
                Text("\(friend.trustScore)")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundColor(trustColor)
                Text("信頼度")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.5))
            }
            
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.white.opacity(0.3))
        }
        .padding()
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 16))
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

// MARK: - フレンド追加ビュー

struct AddFriendView: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var multipeerManager: MultipeerManager
    @State private var message = ""
    @State private var showHighFiveMode = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.1, green: 0.1, blue: 0.15)
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        // ハイタッチモード切り替え
                        VStack(spacing: 12) {
                            Button(action: { showHighFiveMode.toggle() }) {
                                HStack {
                                    Image(systemName: showHighFiveMode ? "hand.raised.fill" : "hand.raised")
                                        .font(.title2)
                                    VStack(alignment: .leading) {
                                        Text("ハイタッチで追加")
                                            .font(.headline)
                                        Text("デバイスを近づけて振る")
                                            .font(.caption)
                                            .foregroundColor(.white.opacity(0.7))
                                    }
                                    Spacer()
                                    Image(systemName: showHighFiveMode ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(showHighFiveMode ? .green : .white.opacity(0.3))
                                }
                                .foregroundColor(.white)
                                .padding()
                                .background(Color.white.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            
                            if showHighFiveMode {
                                HighFiveDetectionView(multipeerManager: multipeerManager)
                            }
                        }
                        .padding(.horizontal)
                        
                        // 近くのデバイス
                        VStack(alignment: .leading, spacing: 12) {
                            Text("近くのデバイス")
                                .font(.headline)
                                .foregroundColor(.white)
                                .padding(.horizontal)
                            
                            if multipeerManager.connectedPeers.isEmpty {
                                HStack {
                                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                                        .foregroundColor(.white.opacity(0.5))
                                    Text("近くにデバイスが見つかりません")
                                        .foregroundColor(.white.opacity(0.5))
                                }
                                .padding()
                                .frame(maxWidth: .infinity)
                                .background(Color.white.opacity(0.05))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .padding(.horizontal)
                            } else {
                                ForEach(multipeerManager.connectedPeers, id: \.displayName) { peer in
                                    Button(action: {
                                        FriendManager.shared.sendFriendRequest(
                                            to: peer.displayName,
                                            publicKey: Data(),
                                            message: message,
                                            via: multipeerManager
                                        )
                                        dismiss()
                                    }) {
                                        HStack {
                                            ZStack {
                                                Circle()
                                                    .fill(Color.blue.opacity(0.3))
                                                    .frame(width: 44, height: 44)
                                                Image(systemName: "person.fill")
                                                    .foregroundColor(.blue)
                                            }
                                            
                                            Text(peer.displayName)
                                                .foregroundColor(.white)
                                            
                                            Spacer()
                                            
                                            Text("追加")
                                                .font(.caption.weight(.semibold))
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(Color.blue)
                                                .clipShape(Capsule())
                                        }
                                        .padding()
                                        .background(Color.white.opacity(0.05))
                                        .clipShape(RoundedRectangle(cornerRadius: 16))
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }
                        
                        // メッセージ
                        VStack(alignment: .leading, spacing: 8) {
                            Text("メッセージ（任意）")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.7))
                            
                            TextField("自己紹介など", text: $message, axis: .vertical)
                                .padding()
                                .background(Color.white.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .foregroundColor(.white)
                                .lineLimit(3...6)
                        }
                        .padding(.horizontal)
                    }
                    .padding(.vertical)
                }
            }
            .navigationTitle("フレンド追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("キャンセル") { dismiss() }
                        .foregroundColor(.white)
                }
            }
        }
    }
}

struct HighFiveDetectionView: View {
    @State private var isDetecting = false
    @StateObject private var motionManager = MotionManager()
    @ObservedObject var multipeerManager: MultipeerManager
    @State private var detectedPeers: [MCPeerID] = []
    
    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(Color.blue.opacity(0.3), lineWidth: 3)
                    .frame(width: 120, height: 120)
                    .scaleEffect(isDetecting ? 1.3 : 1.0)
                    .opacity(isDetecting ? 0 : 1)
                
                Circle()
                    .fill(motionManager.isShaking ? Color.green.opacity(0.3) : Color.blue.opacity(0.2))
                    .frame(width: 100, height: 100)
                
                Image(systemName: motionManager.isShaking ? "hand.raised.fill" : "hand.raised")
                    .font(.system(size: 44))
                    .foregroundColor(motionManager.isShaking ? .green : .blue)
            }
            
            if motionManager.isShaking {
                Text("検出中...")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.green)
            } else {
                Text("デバイスを振ってハイタッチを検出")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))
            }
            
            // 検出されたピア
            if !detectedPeers.isEmpty {
                VStack(spacing: 8) {
                    Text("検出されたデバイス")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.8))
                    
                    ForEach(detectedPeers, id: \.displayName) { peer in
                        Button(action: {
                            FriendManager.shared.sendFriendRequest(
                                to: peer.displayName,
                                publicKey: Data(),
                                message: "ハイタッチで追加",
                                via: multipeerManager
                            )
                        }) {
                            HStack {
                                Image(systemName: "person.fill")
                                Text(peer.displayName)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                            }
                            .foregroundColor(.white)
                            .padding(8)
                            .background(Color.green.opacity(0.2))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .padding()
                .background(Color.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding()
        .onAppear {
            motionManager.startDetection()
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: false)) {
                isDetecting = true
            }
        }
        .onDisappear {
            motionManager.stopDetection()
        }
        .onChange(of: motionManager.isShaking) { _, isShaking in
            if isShaking {
                // 振動中は近くのピアを検出
                detectedPeers = multipeerManager.connectedPeers
            }
        }
    }
}

// MARK: - Motion Manager (ハイタッチ検出)

import CoreMotion

@MainActor
class MotionManager: ObservableObject {
    private let motionManager = CMMotionManager()
    @Published var isShaking = false
    
    private var lastShakeTime: Date = Date()
    private let shakeThreshold: Double = 2.0 // 加速度の閾値
    private let shakeInterval: TimeInterval = 0.5 // 振動間隔
    
    func startDetection() {
        guard motionManager.isAccelerometerAvailable else {
            print("⚠️ 加速度センサーが利用できません")
            return
        }
        
        motionManager.accelerometerUpdateInterval = 0.1
        motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, error in
            guard let self = self, let data = data else { return }
            
            let acceleration = sqrt(
                pow(data.acceleration.x, 2) +
                pow(data.acceleration.y, 2) +
                pow(data.acceleration.z, 2)
            )
            
            let now = Date()
            if acceleration > self.shakeThreshold && now.timeIntervalSince(self.lastShakeTime) > self.shakeInterval {
                self.lastShakeTime = now
                self.isShaking = true
                
                // 0.5秒後にリセット
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.isShaking = false
                }
            }
        }
    }
    
    func stopDetection() {
        motionManager.stopAccelerometerUpdates()
        isShaking = false
    }
}

#Preview {
    FriendListView(multipeerManager: MultipeerManager())
}
