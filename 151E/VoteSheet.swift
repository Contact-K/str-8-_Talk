import SwiftUI

// MARK: - 緊急昇格投票シート
struct EscalationVoteSheet: View {
    let threadTitle: String
    let participants: [String]
    @Binding var votes: [String: Bool]
    @Binding var isPresented: Bool
    var onVote: (String, Bool) -> Void
    
    private let myName = UIDevice.current.name
    
    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                Text("緊急昇格投票")
                    .font(.title2.weight(.bold))
                    .padding(.top, 16)
                Text("スレッド『\(threadTitle)』を緊急スレッドに昇格させますか？")
                    .font(.body)
                    .multilineTextAlignment(.center)
                List {
                    ForEach(participants, id: \.self) { name in
                        HStack {
                            Text(name == myName ? "あなた" : name)
                            Spacer()
                            if name == myName {
                                if let voted = votes[name] {
                                    HStack(spacing: 8) {
                                        Image(systemName: voted ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .foregroundColor(voted ? .green : .red)
                                        Text(voted ? "賛成" : "反対")
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                    }
                                } else {
                                    HStack(spacing: 12) {
                                        Button("賛成") {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            votes[name] = true
                                            onVote(name, true)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        Button("反対") {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            votes[name] = false
                                            onVote(name, false)
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }
                            } else {
                                if let voted = votes[name] {
                                    HStack(spacing: 8) {
                                        Image(systemName: voted ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .foregroundColor(voted ? .green : .red)
                                        Text(voted ? "賛成" : "反対")
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                    }
                                } else {
                                    Text("未投票")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                Button("閉じる") {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    isPresented = false
                }
                .padding(.bottom, 16)
            }
            .navigationTitle("緊急昇格投票")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct VoteSheet: View {
    let threadTitle: String
    let participants: [String]
    @Binding var votes: [String: Bool] // ユーザー名:投票可否
    @Binding var isPresented: Bool
    var onVote: (String, Bool) -> Void
    
    private let myName = UIDevice.current.name
    
    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                Text("延長投票")
                    .font(.title2.weight(.bold))
                    .padding(.top, 16)
                Text("スレッド『\(threadTitle)』の延長に賛成しますか？")
                    .font(.body)
                    .multilineTextAlignment(.center)
                List {
                    ForEach(participants, id: \.self) { name in
                        HStack {
                            Text(name == myName ? "あなた" : name)
                            Spacer()
                            if name == myName {
                                // 自分のみ投票可能
                                if let voted = votes[name] {
                                    HStack(spacing: 8) {
                                        Image(systemName: voted ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .foregroundColor(voted ? .green : .red)
                                        Text(voted ? "賛成" : "反対")
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                    }
                                } else {
                                    HStack(spacing: 12) {
                                        Button("賛成") {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            votes[name] = true
                                            onVote(name, true)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        Button("反対") {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            votes[name] = false
                                            onVote(name, false)
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }
                            } else {
                                // 他のユーザーは結果のみ表示
                                if let voted = votes[name] {
                                    HStack(spacing: 8) {
                                        Image(systemName: voted ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .foregroundColor(voted ? .green : .red)
                                        Text(voted ? "賛成" : "反対")
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                    }
                                } else {
                                    Text("未投票")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                Button("閉じる") {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    isPresented = false
                }
                .padding(.bottom, 16)
            }
            .navigationTitle("延長投票")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
