import SwiftUI
import MWDATCore
import MWDATCamera
import UIKit

struct QuickPocView: View {
    @StateObject private var viewModel: ApparelViewModel = {
        // Auto-switch to live Azure backend when a non-local base URL is configured.
        let base = (Bundle.main.object(forInfoDictionaryKey: "PUREGREENS_RAG_BASE_URL") as? String) ?? ""
        let normalized = base.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let useMock = normalized.isEmpty || normalized.contains("localhost") || normalized.contains("127.0.0.1")
        return ApparelViewModel(useMock: useMock)
    }()

    @State private var showCameraOptions: Bool = false
    @State private var showIPhoneCamera: Bool = false
    @State private var showPhotoLibrary: Bool = false
    @State private var showCameraUnavailableAlert: Bool = false
    @State private var showGlassesHelp: Bool = false

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                GlassesStatusBanner(
                    registrationState: viewModel.registrationState,
                    hasActiveDevice: viewModel.hasActiveDevice,
                    sessionState: viewModel.sessionState,
                    onConnectTapped: {
                        viewModel.connectGlasses()
                    },
                    onHelpTapped: {
                        showGlassesHelp = true
                    }
                )
                .padding(.horizontal)
                .padding(.top, 6)

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(viewModel.chatMessages) { msg in
                                ChatBubble(message: msg)
                                    .id(msg.id)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: viewModel.chatMessages.count) { _, _ in
                        guard let last = viewModel.chatMessages.last else { return }
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }

                Spacer()

                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        TextField("Ask about a product (e.g., “Tell me about Vicks VapoRub”)", text: $viewModel.chatDraft)
                            .textFieldStyle(.roundedBorder)

                        Button {
                            showCameraOptions = true
                        } label: {
                            Image(systemName: "camera")
                        }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.isSearching)

                        Button("Send") {
                            Task { await viewModel.sendChat() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(viewModel.isSearching || viewModel.chatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 10)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Concierge")
                        .font(.headline)
                }
            }
        }
        .onOpenURL { url in
            viewModel.handleOpenURL(url)
        }
        .confirmationDialog("Use camera", isPresented: $showCameraOptions, titleVisibility: .visible) {
            Button("iPhone Camera") {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    showIPhoneCamera = true
                } else {
                    showCameraUnavailableAlert = true
                }
            }
            Button("Photo Library") {
                showPhotoLibrary = true
            }
            Button("Meta Glasses Camera") {
                // Make glasses connectivity explicit before capture.
                if viewModel.registrationState != .registered {
                    viewModel.connectGlasses()
                    showGlassesHelp = true
                } else if !viewModel.hasActiveDevice {
                    showGlassesHelp = true
                } else {
                    viewModel.captureFromGlasses()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showIPhoneCamera) {
            ImagePicker(
                sourceType: UIImagePickerController.SourceType.camera,
                onImagePicked: { image in
                    showIPhoneCamera = false
                    Task { await viewModel.handleCapturedIPhonePhoto(image) }
                },
                onCancel: {
                    showIPhoneCamera = false
                }
            )
        }
        .sheet(isPresented: $showPhotoLibrary) {
            ImagePicker(
                sourceType: UIImagePickerController.SourceType.photoLibrary,
                onImagePicked: { image in
                    showPhotoLibrary = false
                    Task { await viewModel.handleCapturedIPhonePhoto(image) }
                },
                onCancel: {
                    showPhotoLibrary = false
                }
            )
        }
        .alert("Camera unavailable", isPresented: $showCameraUnavailableAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The iPhone camera is not available on this device.")
        }
        .sheet(isPresented: $showGlassesHelp) {
            GlassesHelpSheet(
                registrationState: viewModel.registrationState,
                hasActiveDevice: viewModel.hasActiveDevice,
                onConnectTapped: { viewModel.connectGlasses() }
            )
        }
    }
}

private struct GlassesStatusBanner: View {
    let registrationState: RegistrationState
    let hasActiveDevice: Bool
    let sessionState: StreamSessionState
    let onConnectTapped: () -> Void
    let onHelpTapped: () -> Void

    private var isRegistered: Bool { registrationState == .registered }
    private var isConnected: Bool { hasActiveDevice }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isRegistered && isConnected ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundColor(isRegistered && isConnected ? .green : .orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Glasses")
                    .font(.caption)
                    .foregroundColor(.secondary)

                if !isRegistered {
                    Text("Not linked")
                        .font(.subheadline)
                } else if !isConnected {
                    Text("Not connected to this app")
                        .font(.subheadline)
                } else {
                    Text(sessionState == .streaming ? "Connected (camera ready)" : "Connected")
                        .font(.subheadline)
                }
            }

            Spacer()

            if !isRegistered {
                Button("Connect") { onConnectTapped() }
                    .buttonStyle(.borderedProminent)
            } else if !isConnected {
                Button("Help") { onHelpTapped() }
                    .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct GlassesHelpSheet: View {
    let registrationState: RegistrationState
    let hasActiveDevice: Bool
    let onConnectTapped: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                Text("To use the glasses camera, your app must be linked in Meta View and the SDK must see an active device.")
                    .font(.body)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Checklist")
                        .font(.headline)
                    Text("1) Open Meta View and confirm the glasses are connected.")
                    Text("2) If prompted, approve permissions for this app.")
                    Text("3) Return here and try Meta Glasses Camera again.")
                }
                .font(.subheadline)

                if registrationState != .registered {
                    Button("Open Meta View to connect") {
                        onConnectTapped()
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 6)
                } else if !hasActiveDevice {
                    Text("Status: Meta View shows connected, but the SDK hasn’t exposed an active device to this app yet. Re-open Meta View once, then come back.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .padding(.top, 6)
                }

                Spacer()
            }
            .padding(16)
            .navigationTitle("Glasses connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct ChatBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .assistant {
                bubble(alignment: .leading, color: Color.blue.opacity(0.08), textColor: .primary)
                Spacer(minLength: 40)
            } else if message.role == .user {
                Spacer(minLength: 40)
                bubble(alignment: .trailing, color: Color.blue.opacity(0.20), textColor: .primary)
            } else {
                Spacer(minLength: 40)
                bubble(alignment: .center, color: Color.secondary.opacity(0.12), textColor: .secondary)
                Spacer(minLength: 40)
            }
        }
    }

    @ViewBuilder
    private func bubble(alignment: HorizontalAlignment, color: Color, textColor: Color) -> some View {
        VStack(alignment: alignment, spacing: 8) {
            if let data = message.imageData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 220, height: 160)
                    .clipped()
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.black.opacity(0.08)))
            }

            if !message.text.isEmpty {
                Text(message.text)
                    .foregroundColor(textColor)
                    .font(.subheadline)
            }

            if let product = message.product {
                ProductCard(product: product, reasoning: message.reasoning)
                    .padding(.top, 2)
            }
        }
        .padding(12)
        .background(color)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ProductCard: View {
    let product: Product
    let reasoning: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading) {
                    Text(product.name)
                        .font(.headline)
                    Text("SKU: \(product.sku)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if let price = product.price {
                    Text("$\(price, specifier: "%.2f")")
                        .font(.title3)
                        .bold()
                        .foregroundColor(.blue)
                }
            }

            Divider()

            if let desc = product.description {
                Text(desc)
                    .font(.body)
            }

            HStack {
                if let material = product.material {
                    Label(material, systemImage: "leaf")
                } else if let brand = product.brand {
                    Label(brand, systemImage: "tag")
                }
                Spacer()
                Text((product.inStock ?? true) ? "✅ In Stock" : "❌ Out of Stock")
            }
            .font(.caption)

            if let offers = product.offers, !offers.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Offers:")
                        .font(.caption)
                        .bold()
                    ForEach(offers, id: \.self) { offer in
                        Text("• \(offer)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            if let reasoning, !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                DisclosureGroup("Why this match?") {
                    Text(reasoning)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.top, 2)
                }
                .font(.caption)
                .padding(.top, 4)
            }
        }
        .padding()
        .background(Color.blue.opacity(0.05))
        .cornerRadius(12)
    }
}

#Preview {
    QuickPocView()
}
