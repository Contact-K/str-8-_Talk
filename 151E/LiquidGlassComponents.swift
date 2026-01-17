import SwiftUI

// MARK: - Liquid Glass Design System

/// Liquid Glass風の背景エフェクト
struct LiquidGlassBackground: View {
    var color: Color = .white
    var opacity: Double = 0.1
    var blur: CGFloat = 0.8

    var body: some View {
        ZStack {
            // ベースのグラデーション
            LinearGradient(
                colors: [
                    color.opacity(opacity * 1.5),
                    color.opacity(opacity * 0.5)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 内側のハイライト
            LinearGradient(
                colors: [
                    Color.white.opacity(0.2),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .center
            )
        }
        .blur(radius: blur)
    }
}

// MARK: - Glass Button

struct GlassButton: View {
    let title: String
    var icon: String? = nil
    var color: Color = .blue
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundColor(isEnabled ? .white : .white.opacity(0.5))
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(
                ZStack {
                    // グラスエフェクト
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.ultraThinMaterial)

                    // カラーオーバーレイ
                    RoundedRectangle(cornerRadius: 16)
                        .fill(
                            LinearGradient(
                                colors: [
                                    color.opacity(isEnabled ? 0.6 : 0.2),
                                    color.opacity(isEnabled ? 0.3 : 0.1)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    // 上部ハイライト
                    RoundedRectangle(cornerRadius: 16)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.3),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )

                    // ボーダー
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.4),
                                    Color.white.opacity(0.1)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                }
            )
            .shadow(color: color.opacity(0.3), radius: 8, x: 0, y: 4)
        }
        .disabled(!isEnabled)
    }
}

// MARK: - Glass Capsule Button

struct GlassCapsuleButton: View {
    let title: String
    var icon: String? = nil
    var color: Color = .blue
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .foregroundColor(isEnabled ? .white : .white.opacity(0.5))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                ZStack {
                    Capsule()
                        .fill(.ultraThinMaterial)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    color.opacity(isEnabled ? 0.5 : 0.15),
                                    color.opacity(isEnabled ? 0.25 : 0.08)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    // 上部ハイライト
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.25),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )

                    Capsule()
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.35),
                                    Color.white.opacity(0.1)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.5
                        )
                }
            )
            .shadow(color: color.opacity(0.2), radius: 4, x: 0, y: 2)
        }
        .disabled(!isEnabled)
    }
}

// MARK: - Glass Card

struct GlassCard<Content: View>: View {
    var color: Color = .white
    var cornerRadius: CGFloat = 20
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .background(
                ZStack {
                    // グラス背景
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(.ultraThinMaterial)

                    // カラーティント
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(color.opacity(0.05))

                    // 上部ハイライト
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.15),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )

                    // ボーダー
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.3),
                                    Color.white.opacity(0.08)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                }
            )
            .shadow(color: Color.black.opacity(0.1), radius: 10, x: 0, y: 5)
    }
}

// MARK: - Glass Pill (Tag/Badge)

struct GlassPill: View {
    let text: String
    var icon: String? = nil
    var color: Color = .blue

    var body: some View {
        HStack(spacing: 4) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.caption2)
            }
            Text(text)
                .font(.caption2.weight(.medium))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            ZStack {
                Capsule()
                    .fill(.ultraThinMaterial)

                Capsule()
                    .fill(color.opacity(0.3))

                Capsule()
                    .stroke(Color.white.opacity(0.2), lineWidth: 0.5)
            }
        )
    }
}

// MARK: - Glass Navigation Bar

struct GlassNavigationBar: View {
    let title: String
    var subtitle: String? = nil
    var trailingContent: AnyView? = nil

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                }
            }

            Spacer()

            if let trailing = trailingContent {
                trailing
            }
        }
        .padding()
        .background(
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)

                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.1),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
        )
    }
}

// MARK: - Glass Tab Indicator

struct GlassTabIndicator: View {
    let title: String
    var icon: String? = nil
    let isSelected: Bool
    var color: Color = .blue
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.subheadline)
                }
                Text(title)
                    .font(.subheadline.weight(isSelected ? .bold : .medium))
            }
            .foregroundColor(isSelected ? .white : .white.opacity(0.6))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                ZStack {
                    if isSelected {
                        Capsule()
                            .fill(.ultraThinMaterial)

                        Capsule()
                            .fill(color.opacity(0.4))

                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.2),
                                        Color.clear
                                    ],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )

                        Capsule()
                            .stroke(color.opacity(0.5), lineWidth: 1)
                    } else {
                        Capsule()
                            .fill(Color.white.opacity(0.05))
                    }
                }
            )
            .animation(.spring(response: 0.3), value: isSelected)
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Preview

#Preview {
    ZStack {
        LinearGradient(
            colors: [
                Color(red: 0.05, green: 0.08, blue: 0.15),
                Color(red: 0.02, green: 0.05, blue: 0.10)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()

        VStack(spacing: 20) {
            GlassButton(title: "Glass Button", icon: "star.fill", color: .blue) {}

            GlassCapsuleButton(title: "Capsule", icon: "gift.fill", color: .orange) {}

            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Glass Card")
                        .font(.headline)
                        .foregroundColor(.white)
                    Text("This is a sample card with liquid glass effect")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                }
                .padding()
            }
            .padding(.horizontal)

            HStack {
                GlassPill(text: "Tag", icon: "tag.fill", color: .green)
                GlassPill(text: "New", color: .red)
            }

            HStack {
                GlassTabIndicator(title: "Home", icon: "house.fill", isSelected: true, color: .cyan) {}
                GlassTabIndicator(title: "Settings", icon: "gear", isSelected: false) {}
            }
        }
    }
}
