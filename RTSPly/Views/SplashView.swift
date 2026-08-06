//
//  SplashView.swift
//  RTSP watcher
//

import SwiftUI

/// The in-app logo: a camera lens with broadcast waves on a gradient tile.
/// Mirrors the design of the app icon.
struct AppLogoView: View {
    var size: CGFloat = 120

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                .fill(
                    LinearGradient(colors: [Color(red: 0.29, green: 0.27, blue: 0.92),
                                            Color(red: 0.02, green: 0.71, blue: 0.85)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )

            // Lens body
            Circle()
                .fill(Color(red: 0.04, green: 0.07, blue: 0.16).opacity(0.96))
                .frame(width: size * 0.53, height: size * 0.53)

            // Lens ring
            Circle()
                .stroke(.white, lineWidth: size * 0.042)
                .frame(width: size * 0.37, height: size * 0.37)

            // Iris
            Circle()
                .fill(
                    RadialGradient(colors: [Color(red: 0.45, green: 0.85, blue: 1.0),
                                            Color(red: 0.05, green: 0.35, blue: 0.85)],
                                   center: UnitPoint(x: 0.4, y: 0.35),
                                   startRadius: 0, endRadius: size * 0.12)
                )
                .frame(width: size * 0.22, height: size * 0.22)

            // Highlight
            Circle()
                .fill(.white.opacity(0.9))
                .frame(width: size * 0.05, height: size * 0.05)
                .offset(x: -size * 0.035, y: -size * 0.045)

            // Broadcast waves (top right)
            signalArc(radiusFactor: 0.33)
            signalArc(radiusFactor: 0.42)
        }
        .frame(width: size, height: size)
    }

    private func signalArc(radiusFactor: CGFloat) -> some View {
        Circle()
            .trim(from: 0.78, to: 0.90)
            .stroke(.white.opacity(0.95),
                    style: StrokeStyle(lineWidth: size * 0.04, lineCap: .round))
            .frame(width: size * radiusFactor * 2, height: size * radiusFactor * 2)
    }
}

/// Animated loading screen shown while the app starts up.
struct SplashView: View {
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.03, green: 0.05, blue: 0.12),
                                    Color(red: 0.07, green: 0.10, blue: 0.22)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                AppLogoView(size: 132)
                    .shadow(color: Color(red: 0.02, green: 0.71, blue: 0.85)
                        .opacity(isPulsing ? 0.55 : 0.25),
                            radius: isPulsing ? 34 : 18)
                    .scaleEffect(isPulsing ? 1.03 : 0.97)

                Text("RTSP Watcher")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text("Your cameras at a glance")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.55))

                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
                    .padding(.top, 6)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }
}

#Preview("Splash") {
    SplashView()
        .frame(width: 900, height: 560)
}
