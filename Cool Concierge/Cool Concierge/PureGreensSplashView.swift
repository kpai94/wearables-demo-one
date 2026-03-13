import SwiftUI

struct PureGreensSplashView: View {
    @State private var animateIn: Bool = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.46, blue: 0.27),
                    Color(red: 0.20, green: 0.78, blue: 0.39)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 14) {
                Spacer()

                Image("PureGreensLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 320)
                    .shadow(radius: 14, y: 10)
                    .opacity(animateIn ? 1 : 0)
                    .scaleEffect(animateIn ? 1 : 0.98)

                Text("Fresh help, fast answers.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.95))
                    .opacity(animateIn ? 1 : 0)

                Spacer()
            }
            .padding(.horizontal, 24)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.55)) {
                animateIn = true
            }
        }
    }
}

#Preview {
    PureGreensSplashView()
}

