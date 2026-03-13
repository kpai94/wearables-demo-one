import SwiftUI

struct PureGreensHomeView: View {
    @State private var showConcierge: Bool = false

    private struct ShelfItem: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String
        let systemImage: String
    }

    private let items: [ShelfItem] = [
        .init(title: "Vitamins", subtitle: "Daily essentials", systemImage: "pills"),
        .init(title: "First Aid", subtitle: "Bandages & more", systemImage: "cross.case"),
        .init(title: "Wellness", subtitle: "Immune support", systemImage: "leaf"),
        .init(title: "Skincare", subtitle: "Gentle care", systemImage: "sparkles"),
        .init(title: "Cough & Cold", subtitle: "Relief", systemImage: "lungs"),
        .init(title: "Hydration", subtitle: "Electrolytes", systemImage: "drop"),
    ]

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .center, spacing: 14) {
                        Text("PureGreens")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .multilineTextAlignment(.center)

                        Text("Browse categories, then tap Concierge for help.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            ForEach(items) { item in
                                VStack(alignment: .center, spacing: 8) {
                                    Image(systemName: item.systemImage)
                                        .font(.title2)
                                        .foregroundStyle(Color(red: 0.06, green: 0.46, blue: 0.27))
                                    Text(item.title)
                                        .font(.headline)
                                        .multilineTextAlignment(.center)
                                    Text(item.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, minHeight: 92, alignment: .top)
                                // Avoid `Material` here to prevent a brief “light → dark” flash on first render.
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color(.secondarySystemGroupedBackground))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(.gray.opacity(0.15))
                                )
                                .shadow(color: .black.opacity(0.06), radius: 10, y: 6)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(18)
                }

                Button {
                    showConcierge = true
                } label: {
                    Image(systemName: "message.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(16)
                        .background(
                            Circle()
                                .fill(Color(red: 0.06, green: 0.46, blue: 0.27))
                                .shadow(radius: 12, y: 6)
                        )
                        .accessibilityLabel("Concierge")
                }
                .padding(18)
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showConcierge) {
            QuickPocView()
        }
    }
}

#Preview {
    PureGreensHomeView()
}

