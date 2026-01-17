import SwiftUI
import MultipeerConnectivity // Importを追加

struct P2PDebugView: View {
    @ObservedObject var multipeerManager: MultipeerManager
    @State private var messageText = ""
    
    var body: some View {
        List {
            Section(header: Text("接続状況")) {
                Text("接続ピア数: \(multipeerManager.connectedPeers.count)")
                ForEach(multipeerManager.connectedPeers, id: \.self) { peer in
                    Text(peer.displayName)
                }
            }
            
            Section(header: Text("スレッド")) {
                ForEach(multipeerManager.threads) { thread in
                    VStack(alignment: .leading) {
                        Text(thread.title).font(.headline)
                        Text("メッセージ: \(thread.messages.count)件")
                        Button("テスト送信") {
                            // 引数ラベルを追加
                            multipeerManager.sendMessage(
                                to: thread.id,
                                content: "Test Message from Debug"
                            )
                        }
                    }
                }
            }
            
            Section {
                Button("全切断") {
                    multipeerManager.stopAll()
                }
                .foregroundColor(.red)
            }
        }
        .navigationTitle("P2P デバッグ")
    }
}
