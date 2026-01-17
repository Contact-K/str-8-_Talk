import SwiftUI
import SpriteKit

// MARK: - 水槽シーン（SpriteKit）

class AquariumScene: SKScene {
    var threads: [Thread] = []
    var fishes: [FishNode] = []
    var onFishTapped: ((Thread) -> Void)?
    
    override func didMove(to view: SKView) {
        backgroundColor = .clear
        setupWaterEffects()
    }
    
    private func setupWaterEffects() {
        // 水草（下部）
        for i in 0..<8 {
            let seaweed = createSeaweed()
            seaweed.position = CGPoint(
                x: CGFloat(i) * (size.width / 7),
                y: 20
            )
            addChild(seaweed)
        }
        
        // 泡のエミッター
        if let bubbleEmitter = createBubbleEmitter() {
            bubbleEmitter.position = CGPoint(x: size.width / 2, y: 0)
            addChild(bubbleEmitter)
        }
    }
    
    private func createSeaweed() -> SKNode {
        let seaweed = SKSpriteNode(color: .green.withAlphaComponent(0.3), size: CGSize(width: 8, height: 60))
        seaweed.anchorPoint = CGPoint(x: 0.5, y: 0)
        
        // ゆらゆらアニメーション
        let swayRight = SKAction.rotate(toAngle: 0.1, duration: 2)
        let swayLeft = SKAction.rotate(toAngle: -0.1, duration: 2)
        let sway = SKAction.sequence([swayRight, swayLeft])
        seaweed.run(SKAction.repeatForever(sway))
        
        return seaweed
    }
    
    private func createBubbleEmitter() -> SKEmitterNode? {
        let emitter = SKEmitterNode()
        emitter.particleTexture = SKTexture(imageNamed: "spark") // システムテクスチャ
        emitter.particleBirthRate = 2
        emitter.particleLifetime = 4
        emitter.particleSpeed = 30
        emitter.particleSpeedRange = 10
        emitter.emissionAngle = .pi / 2
        emitter.emissionAngleRange = 0.3
        emitter.particleAlpha = 0.3
        emitter.particleAlphaSpeed = -0.1
        emitter.particleScale = 0.1
        emitter.particleScaleRange = 0.05
        emitter.particleColor = .white
        emitter.particleColorBlendFactor = 1
        emitter.position = CGPoint(x: 0, y: 0)
        emitter.particlePositionRange = CGVector(dx: size.width, dy: 0)
        return emitter
    }
    
    func updateFishes(with threads: [Thread]) {
        // 既存の魚を削除
        fishes.forEach { $0.removeFromParent() }
        fishes.removeAll()
        
        // 新しい魚を追加
        for thread in threads {
            let fish = FishNode(thread: thread, sceneSize: size)
            fish.position = CGPoint(
                x: CGFloat.random(in: 50...(size.width - 50)),
                y: CGFloat.random(in: 100...(size.height - 100))
            )
            addChild(fish)
            fishes.append(fish)
            fish.startSwimming()
        }
    }
    
    private var selectedFish: FishNode?
    private var isDragging = false
    private var dragStartLocation: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let location = touch.location(in: self)

        // タップ位置に魚がいるか判定（タップ範囲を拡大）
        var closestFish: FishNode?
        var closestDistance: CGFloat = CGFloat.greatestFiniteMagnitude

        for fish in fishes {
            let distance = hypot(location.x - fish.position.x, location.y - fish.position.y)
            // 魚のサイズに応じたタップ判定範囲（最低40pt）
            let hitRadius = max(fish.fishSize / 2 + 30, 40)
            if distance < hitRadius && distance < closestDistance {
                closestFish = fish
                closestDistance = distance
            }
        }

        if let fish = closestFish {
            selectedFish = fish
            dragStartLocation = location
            isDragging = false

            // 魚を一時停止
            fish.pauseSwimming()

            // ハプティクス
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
        }
    }

    private var lastDragLocation: CGPoint?

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first,
              let fish = selectedFish,
              let startLocation = dragStartLocation else { return }

        let location = touch.location(in: self)
        let distance = hypot(location.x - startLocation.x, location.y - startLocation.y)

        // 10pt以上動いたらドラッグと判定
        if distance > 10 {
            isDragging = true
        }

        if isDragging {
            // 向きを更新（前回の位置との比較）
            if let lastLoc = lastDragLocation {
                if location.x > lastLoc.x + 5 {
                    fish.setFacing(right: true)
                } else if location.x < lastLoc.x - 5 {
                    fish.setFacing(right: false)
                }
            }
            lastDragLocation = location

            // 魚を指の位置に追従
            let clampedX = max(30, min(location.x, size.width - 30))
            let clampedY = max(50, min(location.y, size.height - 50))
            fish.position = CGPoint(x: clampedX, y: clampedY)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let fish = selectedFish else { return }

        if !isDragging {
            // タップとして処理
            onFishTapped?(fish.thread)

            // ハプティクス
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
        } else {
            // ドラッグ終了 - 泳ぎを再開
            fish.resumeSwimming()
        }

        selectedFish = nil
        dragStartLocation = nil
        lastDragLocation = nil
        isDragging = false
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let fish = selectedFish {
            fish.resumeSwimming()
        }
        selectedFish = nil
        dragStartLocation = nil
        lastDragLocation = nil
        isDragging = false
    }

    func resumeAllFishes() {
        fishes.forEach { $0.resumeSwimming() }
    }
}

// MARK: - 魚ノード

class FishNode: SKNode {
    let thread: Thread
    let sceneSize: CGSize
    var fishSize: CGFloat
    var swimSpeed: CGFloat
    var fishColor: UIColor
    
    private var fishBody: SKShapeNode!
    private var shadow: SKShapeNode!
    private var isSwimming = false
    private var swimAction: SKAction?
    
    init(thread: Thread, sceneSize: CGSize) {
        self.thread = thread
        self.sceneSize = sceneSize
        
        // 大きさ = 参加人数
        let participantCount = thread.messageCount // 仮にメッセージ数で代用
        switch participantCount {
        case 0...3: fishSize = 35
        case 4...6: fishSize = 50
        default: fishSize = 70
        }
        
        // 速さ = 活発度（最新メッセージの時間で判定）
        let activity: CGFloat
        if let latest = thread.latestMessage {
            let timeSince = Date().timeIntervalSince(latest.timestamp)
            if timeSince < 60 { activity = 60 } // 1分以内 = 超活発
            else if timeSince < 300 { activity = 40 } // 5分以内 = 活発
            else { activity = 20 } // それ以外 = 静か
        } else {
            activity = 20
        }
        swimSpeed = activity
        
        // 色 = カテゴリ
        fishColor = thread.category.uiColor

        super.init()

        // タッチイベントを有効化（親シーンで処理するため、ノード自体は無効のまま）
        isUserInteractionEnabled = false
        setupFish()
    }
    
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupFish() {
        // 魚の本体（シルエット）
        let fishPath = createFishPath(size: fishSize)
        fishBody = SKShapeNode(path: fishPath)

        // 金色の魚スキン: 自分が作成したスレッドで、スキンを購入済みの場合
        // スレッドの最初の参加者を作成者とみなす
        let isMyThread = thread.participants.first == UIDevice.current.name
        if isMyThread && ShopManager.shared.hasGoldenFishSkin {
            fishBody.fillColor = UIColor(red: 1.0, green: 0.84, blue: 0.0, alpha: 1.0) // 金色
            // 金色の光沢エフェクト
            let glowNode = SKShapeNode(path: fishPath)
            glowNode.fillColor = UIColor.white.withAlphaComponent(0.3)
            glowNode.strokeColor = .clear
            glowNode.zPosition = 2
            glowNode.setScale(0.9)
            addChild(glowNode)

            // キラキラアニメーション
            let fadeOut = SKAction.fadeAlpha(to: 0.1, duration: 1.0)
            let fadeIn = SKAction.fadeAlpha(to: 0.4, duration: 1.0)
            glowNode.run(SKAction.repeatForever(SKAction.sequence([fadeOut, fadeIn])))
        } else {
            fishBody.fillColor = fishColor
        }

        fishBody.strokeColor = .clear
        fishBody.zPosition = 1
        addChild(fishBody)

        // 影
        shadow = SKShapeNode(path: fishPath)
        shadow.fillColor = UIColor.black.withAlphaComponent(0.2)
        shadow.strokeColor = .clear
        shadow.position = CGPoint(x: 5, y: -5)
        shadow.zPosition = 0
        addChild(shadow)
    }
    
    private func createFishPath(size: CGFloat) -> CGPath {
        let path = CGMutablePath()
        
        // どうぶつの森風のシンプルな魚シルエット
        let w = size
        let h = size * 0.6
        
        // 体
        path.move(to: CGPoint(x: -w/2, y: 0))
        path.addQuadCurve(to: CGPoint(x: w/4, y: -h/2), control: CGPoint(x: -w/4, y: -h/2))
        path.addQuadCurve(to: CGPoint(x: w/2, y: 0), control: CGPoint(x: w/2, y: -h/3))
        path.addQuadCurve(to: CGPoint(x: w/4, y: h/2), control: CGPoint(x: w/2, y: h/3))
        path.addQuadCurve(to: CGPoint(x: -w/2, y: 0), control: CGPoint(x: -w/4, y: h/2))
        
        // 尾びれ
        path.move(to: CGPoint(x: -w/2, y: 0))
        path.addLine(to: CGPoint(x: -w/2 - w/4, y: -h/3))
        path.addLine(to: CGPoint(x: -w/2 - w/6, y: 0))
        path.addLine(to: CGPoint(x: -w/2 - w/4, y: h/3))
        path.closeSubpath()
        
        return path
    }
    
    func startSwimming() {
        guard !isSwimming else { return }
        isSwimming = true
        
        swim()
    }
    
    private func swim() {
        guard isSwimming else { return }
        
        // ランダムな目的地
        let targetX = CGFloat.random(in: 50...(sceneSize.width - 50))
        let targetY = CGFloat.random(in: 100...(sceneSize.height - 100))
        let target = CGPoint(x: targetX, y: targetY)
        
        // 距離と時間を計算
        let distance = hypot(target.x - position.x, target.y - position.y)
        let duration = TimeInterval(distance / swimSpeed)
        
        // 向きを変更（左向きか右向きか）
        let direction = target.x > position.x ? 1 : -1
        fishBody.xScale = CGFloat(direction)
        shadow.xScale = CGFloat(direction)
        
        // 移動アニメーション
        let moveAction = SKAction.move(to: target, duration: duration)
        
        // 泳ぐ動き（上下に揺れる）
        let wobbleUp = SKAction.moveBy(x: 0, y: 3, duration: 0.3)
        let wobbleDown = SKAction.moveBy(x: 0, y: -3, duration: 0.3)
        let wobble = SKAction.sequence([wobbleUp, wobbleDown])
        let wobbleForever = SKAction.repeat(wobble, count: Int(duration / 0.6))
        
        let group = SKAction.group([moveAction, wobbleForever])
        
        swimAction = SKAction.sequence([
            group,
            SKAction.wait(forDuration: Double.random(in: 0.5...2.0)),
            SKAction.run { [weak self] in self?.swim() }
        ])
        
        run(swimAction!)
    }
    
    func pauseSwimming() {
        isSwimming = false
        removeAllActions()
        
        // ジャンプアニメーション
        let jumpUp = SKAction.moveBy(x: 0, y: 15, duration: 0.15)
        let jumpDown = SKAction.moveBy(x: 0, y: -15, duration: 0.15)
        run(SKAction.sequence([jumpUp, jumpDown]))
    }
    
    func resumeSwimming() {
        startSwimming()
    }
    
    func jump() {
        let jumpUp = SKAction.moveBy(x: 0, y: 20, duration: 0.2)
        let jumpDown = SKAction.moveBy(x: 0, y: -20, duration: 0.2)
        run(SKAction.sequence([jumpUp, jumpDown]))
    }

    func setFacing(right: Bool) {
        let direction: CGFloat = right ? 1 : -1
        fishBody.xScale = direction
        shadow.xScale = direction
    }
}

// MARK: - カテゴリ拡張（色）

extension ThreadCategory {
    var uiColor: UIColor {
        switch self {
        case .crying: return UIColor.systemBlue
        case .hotNow: return UIColor.systemRed
        case .askMe: return UIColor.systemYellow
        case .recommend: return UIColor.systemPink
        case .vent: return UIColor.systemGray
        case .celebrate: return UIColor.systemOrange
        case .scary: return UIColor.systemPurple
        case .surprise: return UIColor.systemCyan
        case .grateful: return UIColor.systemGreen
        case .emergency: return UIColor.red
        case .normal: return UIColor.systemTeal
        }
    }
    
    var swiftUIColor: Color {
        Color(uiColor: uiColor)
    }
}

// MARK: - 水槽ビュー（SwiftUI）

struct AquariumContainerView: View {
    @ObservedObject var multipeerManager: MultipeerManager
    @State private var selectedThread: Thread?
    @State private var showPreview = false
    @State private var scene: AquariumScene?
    
    var body: some View {
        ZStack {
            // 水槽背景
            AquariumBackground()
                .ignoresSafeArea()
            
            // SpriteKitシーン（タッチイベントを有効化）
            SpriteView(scene: createScene(), options: [.allowsTransparency, .ignoresSiblingOrder])
                .ignoresSafeArea()
                .allowsHitTesting(true)
            
            // ヘッダー
            VStack {
                AquariumHeader(threadCount: multipeerManager.threads.count)
                Spacer()
            }
            
            // プレビューオーバーレイ
            if showPreview, let thread = selectedThread {
                ThreadPreviewOverlay(
                    thread: thread,
                    isShowing: $showPreview,
                    onJoin: {
                        // 参加処理
                    }
                )
                .transition(.opacity)
            }
        }
        .onChange(of: multipeerManager.threads) { _, newThreads in
            scene?.updateFishes(with: newThreads)
        }
    }
    
    private func createScene() -> AquariumScene {
        let newScene = AquariumScene()
        newScene.size = UIScreen.main.bounds.size
        newScene.scaleMode = .resizeFill
        newScene.backgroundColor = .clear
        newScene.isUserInteractionEnabled = true // タッチイベントを有効化
        newScene.threads = multipeerManager.threads
        newScene.onFishTapped = { thread in
            selectedThread = thread
            withAnimation(.spring(response: 0.3)) {
                showPreview = true
            }
        }

        DispatchQueue.main.async {
            newScene.updateFishes(with: multipeerManager.threads)
        }

        scene = newScene
        return newScene
    }
}

// MARK: - 水槽ヘッダー

struct AquariumHeader: View {
    let threadCount: Int
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("ホーム")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text("\(threadCount)スレッドが泳いでいます")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 60)
    }
}

// MARK: - スレッドプレビューオーバーレイ

struct ThreadPreviewOverlay: View {
    let thread: Thread
    @Binding var isShowing: Bool
    let onJoin: () -> Void
    
    var body: some View {
        ZStack {
            // 暗いオーバーレイ
            Color.black.opacity(0.7)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.spring(response: 0.3)) {
                        isShowing = false
                    }
                }
            
            VStack(spacing: 0) {
                // 吹き出し（魚の色）
                HStack {
                    Text(thread.category.emoji)
                    Text(thread.category.shortName)
                        .font(.headline)
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(thread.category.swiftUIColor)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                
                // 三角形（吹き出しの矢印）
                Triangle()
                    .fill(thread.category.swiftUIColor)
                    .frame(width: 20, height: 10)
                
                Spacer().frame(height: 20)
                
                // プレビューカード
                ThreadPreviewCard(thread: thread, onJoin: onJoin)
            }
            .padding(.horizontal, 20)
        }
    }
}

struct BubbleArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

// MARK: - プレビューカード

struct ThreadPreviewCard: View {
    let thread: Thread
    let onJoin: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // ヘッダー
            HStack {
                Text(thread.category.emoji)
                    .font(.title)
                Text(thread.title)
                    .font(.title2.bold())
                    .foregroundColor(.white)
                Spacer()
            }
            
            // 情報バー
            HStack(spacing: 16) {
                Label("\(thread.messageCount)件", systemImage: "bubble.left.fill")
                Label(remainingTimeText, systemImage: "clock.fill")
                
                Spacer()
                
                // 活発度
                HStack(spacing: 2) {
                    Image(systemName: "flame.fill")
                    Text(activityLevel)
                }
                .foregroundColor(.orange)
            }
            .font(.caption)
            .foregroundColor(.white.opacity(0.7))
            
            Divider()
                .background(Color.white.opacity(0.2))
            
            // 会話プレビュー
            VStack(alignment: .leading, spacing: 12) {
                Text("💬 最新の会話")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white.opacity(0.6))
                
                if thread.messages.isEmpty {
                    Text("まだ会話がありません")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.5))
                        .padding(.vertical, 20)
                } else {
                    ForEach(thread.messages.suffix(3)) { message in
                        MessagePreviewRow(message: message)
                    }
                }
            }
            
            Divider()
                .background(Color.white.opacity(0.2))
            
            // 参加ボタン
            Button(action: onJoin) {
                HStack {
                    Text("参加する")
                        .font(.headline)
                    Image(systemName: "arrow.right")
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(thread.category.swiftUIColor)
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(Color.white.opacity(0.2), lineWidth: 1)
                )
        )
        .frame(maxWidth: 400)
    }
    
    private var activityLevel: String {
        if let latest = thread.latestMessage {
            let timeSince = Date().timeIntervalSince(latest.timestamp)
            if timeSince < 60 { return "超活発" }
            else if timeSince < 300 { return "活発" }
        }
        return "静か"
    }
    
    private var remainingTimeText: String {
        let defaultDuration: TimeInterval = 15 * 60
        if let firstMessage = thread.messages.first {
            let elapsed = Date().timeIntervalSince(firstMessage.timestamp)
            let remaining = max(0, defaultDuration - elapsed)
            let minutes = Int(remaining / 60)
            if minutes <= 0 { return "まもなく終了" }
            return "あと\(minutes)分"
        }
        return "あと15分"
    }
}

struct MessagePreviewRow: View {
    let message: Message
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(message.senderID)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                Text(message.timestamp, style: .relative)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.5))
            }
            
            Text(message.content)
                .font(.caption)
                .foregroundColor(.white.opacity(0.9))
                .lineLimit(2)
        }
        .padding(10)
        .background(Color.white.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - プレビュー

#Preview {
    AquariumContainerView(multipeerManager: MultipeerManager())
}
