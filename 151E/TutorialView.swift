import SwiftUI
import CoreBluetooth
import Combine

// MARK: - Tutorial Manager

@MainActor
class TutorialManager: ObservableObject {
    static let shared = TutorialManager()

    @Published var hasCompletedTutorial: Bool {
        didSet {
            UserDefaults.standard.set(hasCompletedTutorial, forKey: "has_completed_tutorial")
        }
    }

    @Published var currentStep: TutorialStep = .welcome

    private init() {
        self.hasCompletedTutorial = UserDefaults.standard.bool(forKey: "has_completed_tutorial")
    }

    func completeTutorial() {
        hasCompletedTutorial = true
    }

    func resetTutorial() {
        hasCompletedTutorial = false
        currentStep = .welcome
    }
}

// MARK: - Tutorial Steps

enum TutorialStep: Int, CaseIterable {
    case welcome = 0
    case concept
    case permissions
    case features
    case wheel
    case ready

    var title: String {
        switch self {
        case .welcome: return "ようこそ"
        case .concept: return "コンセプト"
        case .permissions: return "権限設定"
        case .features: return "主な機能"
        case .wheel: return "操作方法"
        case .ready: return "準備完了"
        }
    }

    var subtitle: String {
        switch self {
        case .welcome: return "151E（一期一会）へ"
        case .concept: return "近くの人と、その瞬間だけ"
        case .permissions: return "アプリを使うために"
        case .features: return "できること"
        case .wheel: return "ホイールナビゲーション"
        case .ready: return "さあ、はじめよう"
        }
    }

    var icon: String {
        switch self {
        case .welcome: return "fish.fill"
        case .concept: return "person.2.wave.2.fill"
        case .permissions: return "checkmark.shield.fill"
        case .features: return "sparkles"
        case .wheel: return "dial.medium.fill"
        case .ready: return "hand.thumbsup.fill"
        }
    }

    var color: Color {
        switch self {
        case .welcome: return .cyan
        case .concept: return .purple
        case .permissions: return .green
        case .features: return .orange
        case .wheel: return .blue
        case .ready: return .pink
        }
    }
}

// MARK: - Tutorial View

struct TutorialView: View {
    @StateObject private var tutorialManager = TutorialManager.shared
    @State private var currentStep: TutorialStep = .welcome
    @State private var isAnimating = false
    let onComplete: () -> Void

    var body: some View {
        ZStack {
            // 背景
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.08, blue: 0.15),
                    Color(red: 0.02, green: 0.05, blue: 0.10)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // パーティクル背景
            TutorialParticleBackground()

            VStack(spacing: 0) {
                // プログレスインジケーター
                TutorialProgressIndicator(currentStep: currentStep)
                    .padding(.top, 60)
                    .padding(.horizontal)

                Spacer()

                // コンテンツ
                TabView(selection: $currentStep) {
                    ForEach(TutorialStep.allCases, id: \.self) { step in
                        TutorialStepView(step: step)
                            .tag(step)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut, value: currentStep)

                Spacer()

                // ナビゲーションボタン
                TutorialNavigationButtons(
                    currentStep: $currentStep,
                    onComplete: {
                        tutorialManager.completeTutorial()
                        onComplete()
                    }
                )
                .padding(.horizontal, 24)
                .padding(.bottom, 50)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                isAnimating = true
            }
        }
    }
}

// MARK: - Progress Indicator

struct TutorialProgressIndicator: View {
    let currentStep: TutorialStep

    var body: some View {
        HStack(spacing: 8) {
            ForEach(TutorialStep.allCases, id: \.self) { step in
                Capsule()
                    .fill(step.rawValue <= currentStep.rawValue ? step.color : Color.white.opacity(0.2))
                    .frame(height: 4)
                    .animation(.spring(response: 0.3), value: currentStep)
            }
        }
    }
}

// MARK: - Step Content Views

struct TutorialStepView: View {
    let step: TutorialStep
    @State private var isVisible = false

    var body: some View {
        VStack(spacing: 32) {
            // アイコン
            ZStack {
                Circle()
                    .fill(step.color.opacity(0.2))
                    .frame(width: 120, height: 120)
                    .scaleEffect(isVisible ? 1.0 : 0.5)

                Circle()
                    .fill(step.color.opacity(0.1))
                    .frame(width: 160, height: 160)
                    .scaleEffect(isVisible ? 1.0 : 0.3)

                Image(systemName: step.icon)
                    .font(.system(size: 50))
                    .foregroundColor(step.color)
                    .scaleEffect(isVisible ? 1.0 : 0.5)
            }
            .animation(.spring(response: 0.6, dampingFraction: 0.7).delay(0.1), value: isVisible)

            // タイトル
            VStack(spacing: 8) {
                Text(step.title)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                Text(step.subtitle)
                    .font(.title3)
                    .foregroundColor(step.color)
            }
            .opacity(isVisible ? 1.0 : 0.0)
            .offset(y: isVisible ? 0 : 20)
            .animation(.easeOut(duration: 0.5).delay(0.2), value: isVisible)

            // 説明コンテンツ
            stepContent
                .opacity(isVisible ? 1.0 : 0.0)
                .offset(y: isVisible ? 0 : 30)
                .animation(.easeOut(duration: 0.5).delay(0.3), value: isVisible)
        }
        .padding(.horizontal, 32)
        .onAppear {
            withAnimation {
                isVisible = true
            }
        }
        .onDisappear {
            isVisible = false
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .welcome:
            WelcomeContent()
        case .concept:
            ConceptContent()
        case .permissions:
            PermissionsContent()
        case .features:
            FeaturesContent()
        case .wheel:
            WheelContent()
        case .ready:
            ReadyContent()
        }
    }
}

// MARK: - Step Content Components

struct WelcomeContent: View {
    var body: some View {
        VStack(spacing: 20) {
            Text("近くの人と、今この瞬間だけ繋がる\n新しいコミュニケーション")
                .font(.body)
                .foregroundColor(.white.opacity(0.8))
                .multilineTextAlignment(.center)

            HStack(spacing: 24) {
                FeatureBadge(icon: "wifi.slash", label: "サーバー不要", color: .cyan)
                FeatureBadge(icon: "lock.fill", label: "完全匿名", color: .green)
                FeatureBadge(icon: "timer", label: "時限式", color: .orange)
            }
        }
    }
}

struct ConceptContent: View {
    var body: some View {
        VStack(spacing: 24) {
            Text("物理的に近くにいる人とだけ\nBluetooth経由でつながります")
                .font(.body)
                .foregroundColor(.white.opacity(0.8))
                .multilineTextAlignment(.center)

            VStack(spacing: 16) {
                ConceptRow(icon: "person.2.fill", title: "近接限定", description: "半径数十メートル以内の人だけ")
                ConceptRow(icon: "clock.fill", title: "期限付き", description: "会話は15分〜1時間で自動消滅")
                ConceptRow(icon: "eye.slash.fill", title: "プライバシー", description: "位置情報は一切使用しません")
            }
        }
    }
}

struct PermissionsContent: View {
    @State private var bluetoothGranted = false
    @State private var localNetworkGranted = false

    var body: some View {
        VStack(spacing: 24) {
            Text("以下の権限が必要です")
                .font(.body)
                .foregroundColor(.white.opacity(0.8))

            VStack(spacing: 16) {
                PermissionRow(
                    icon: "antenna.radiowaves.left.and.right",
                    title: "Bluetooth",
                    description: "近くのユーザーを検出するために必要",
                    isGranted: bluetoothGranted
                )

                PermissionRow(
                    icon: "network",
                    title: "ローカルネットワーク",
                    description: "P2P通信を行うために必要",
                    isGranted: localNetworkGranted
                )
            }

            Button(action: requestPermissions) {
                HStack {
                    Image(systemName: "checkmark.shield.fill")
                    Text("権限を許可する")
                        .fontWeight(.semibold)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 32)
                .padding(.vertical, 14)
                .background(
                    Capsule()
                        .fill(Color.green)
                )
            }
            .padding(.top, 8)
        }
    }

    private func requestPermissions() {
        // パーミッション要求
        PermissionManager.shared.requestRequiredPermissions()

        // UIの更新（実際の状態はシステムが管理）
        withAnimation(.spring()) {
            bluetoothGranted = true
            localNetworkGranted = true
        }
    }
}

struct FeaturesContent: View {
    var body: some View {
        VStack(spacing: 20) {
            FeatureRow(icon: "fish.fill", title: "水槽UI", description: "スレッドが魚として泳ぐ", color: .cyan)
            FeatureRow(icon: "bubble.left.and.bubble.right.fill", title: "匿名チャット", description: "時限式の匿名会話", color: .purple)
            FeatureRow(icon: "person.2.fill", title: "フレンド", description: "信頼できる相手と繋がる", color: .green)
            FeatureRow(icon: "megaphone.fill", title: "広告", description: "近くの情報を共有", color: .orange)
        }
    }
}

struct WheelContent: View {
    @State private var demoRotation: Double = 0

    var body: some View {
        VStack(spacing: 24) {
            Text("画面下部のホイールを回して\nタブを切り替えます")
                .font(.body)
                .foregroundColor(.white.opacity(0.8))
                .multilineTextAlignment(.center)

            // ミニホイールデモ
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.1), lineWidth: 2)
                    .frame(width: 120, height: 120)

                ForEach(0..<5) { index in
                    let angle = Double(index) * 72.0 - 90.0 + demoRotation
                    let radius: CGFloat = 40
                    Circle()
                        .fill(index == 0 ? Color.cyan : Color.white.opacity(0.2))
                        .frame(width: 24, height: 24)
                        .offset(
                            x: cos(angle * .pi / 180) * radius,
                            y: sin(angle * .pi / 180) * radius
                        )
                }

                Image(systemName: "hand.draw.fill")
                    .font(.title2)
                    .foregroundColor(.white.opacity(0.6))
            }
            .onAppear {
                withAnimation(.linear(duration: 4).repeatForever(autoreverses: false)) {
                    demoRotation = 360
                }
            }

            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "hand.draw")
                        .foregroundColor(.blue)
                    Text("スワイプで回転")
                        .foregroundColor(.white.opacity(0.7))
                }
                .font(.caption)

                HStack {
                    Image(systemName: "hand.tap")
                        .foregroundColor(.blue)
                    Text("アイコンタップで選択")
                        .foregroundColor(.white.opacity(0.7))
                }
                .font(.caption)

                HStack {
                    Image(systemName: "chevron.down.circle")
                        .foregroundColor(.blue)
                    Text("折りたたみボタンで最小化")
                        .foregroundColor(.white.opacity(0.7))
                }
                .font(.caption)
            }
        }
    }
}

struct ReadyContent: View {
    var body: some View {
        VStack(spacing: 24) {
            Text("設定完了！\n近くにいる人との\n新しい出会いを楽しもう")
                .font(.body)
                .foregroundColor(.white.opacity(0.8))
                .multilineTextAlignment(.center)

            HStack(spacing: 16) {
                VStack {
                    Image(systemName: "plus.circle.fill")
                        .font(.title)
                        .foregroundColor(.cyan)
                    Text("スレッド作成")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                }

                VStack {
                    Image(systemName: "magnifyingglass")
                        .font(.title)
                        .foregroundColor(.green)
                    Text("フレンド検索")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                }

                VStack {
                    Image(systemName: "star.fill")
                        .font(.title)
                        .foregroundColor(.yellow)
                    Text("スター獲得")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                }
            }
        }
    }
}

// MARK: - Helper Views

struct FeatureBadge: View {
    let icon: String
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(color)
            Text(label)
                .font(.caption2)
                .foregroundColor(.white.opacity(0.7))
        }
    }
}

struct ConceptRow: View {
    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(.purple)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text(description)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct PermissionRow: View {
    let icon: String
    let title: String
    let description: String
    let isGranted: Bool

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(isGranted ? .green : .orange)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text(description)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }

            Spacer()

            Image(systemName: isGranted ? "checkmark.circle.fill" : "circle")
                .foregroundColor(isGranted ? .green : .white.opacity(0.3))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String
    let color: Color

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.2))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .foregroundColor(color)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text(description)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

// MARK: - Navigation Buttons

struct TutorialNavigationButtons: View {
    @Binding var currentStep: TutorialStep
    let onComplete: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            // 戻るボタン
            if currentStep != .welcome {
                Button(action: previousStep) {
                    HStack {
                        Image(systemName: "chevron.left")
                        Text("戻る")
                    }
                    .foregroundColor(.white.opacity(0.7))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
                    .background(Color.white.opacity(0.1))
                    .clipShape(Capsule())
                }
            }

            Spacer()

            // 次へ/完了ボタン
            Button(action: nextStepOrComplete) {
                HStack {
                    Text(currentStep == .ready ? "はじめる" : "次へ")
                        .fontWeight(.semibold)
                    Image(systemName: currentStep == .ready ? "arrow.right" : "chevron.right")
                }
                .foregroundColor(.white)
                .padding(.horizontal, 32)
                .padding(.vertical, 14)
                .background(
                    Capsule()
                        .fill(currentStep.color)
                )
            }
        }
    }

    private func previousStep() {
        guard let currentIndex = TutorialStep.allCases.firstIndex(of: currentStep),
              currentIndex > 0 else { return }
        withAnimation(.spring(response: 0.3)) {
            currentStep = TutorialStep.allCases[currentIndex - 1]
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func nextStepOrComplete() {
        guard let currentIndex = TutorialStep.allCases.firstIndex(of: currentStep) else { return }

        if currentIndex < TutorialStep.allCases.count - 1 {
            withAnimation(.spring(response: 0.3)) {
                currentStep = TutorialStep.allCases[currentIndex + 1]
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onComplete()
        }
    }
}

// MARK: - Particle Background

struct TutorialParticleBackground: View {
    @State private var particles: [TutorialParticle] = []

    var body: some View {
        GeometryReader { geometry in
            ForEach(particles) { particle in
                Circle()
                    .fill(particle.color.opacity(particle.opacity))
                    .frame(width: particle.size, height: particle.size)
                    .position(particle.position)
                    .blur(radius: particle.size / 4)
            }
        }
        .onAppear {
            generateParticles()
        }
    }

    private func generateParticles() {
        let screenSize = UIScreen.main.bounds.size
        particles = (0..<15).map { _ in
            TutorialParticle(
                position: CGPoint(
                    x: CGFloat.random(in: 0...screenSize.width),
                    y: CGFloat.random(in: 0...screenSize.height)
                ),
                size: CGFloat.random(in: 20...80),
                color: [Color.cyan, Color.purple, Color.blue, Color.pink].randomElement()!,
                opacity: Double.random(in: 0.05...0.15)
            )
        }
    }
}

struct TutorialParticle: Identifiable {
    let id = UUID()
    let position: CGPoint
    let size: CGFloat
    let color: Color
    let opacity: Double
}

// MARK: - Preview

#Preview {
    TutorialView {
        print("Tutorial completed")
    }
}
