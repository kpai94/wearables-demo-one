import Foundation
import SwiftUI
import Combine
import MWDATCore
import MWDATCamera
import UIKit

@MainActor
final class ApparelViewModel: ObservableObject {
    @Published var registrationState: RegistrationState
    @Published var devices: [DeviceIdentifier]
    @Published var hasActiveDevice: Bool = false
    @Published var lastStreamError: String = ""
    @Published private(set) var sessionState: StreamSessionState = .stopped

    @Published var isSearching: Bool = false

    @Published var chatMessages: [ChatMessage] = [
        ChatMessage(role: .assistant, text: "Hi — I’m Concierge. Ask me anything about our products.")
    ]
    @Published var chatDraft: String = ""

    private let wearables: WearablesInterface
    private let useMock: Bool
    private let apiClient = RAGAPIClient()

    private let deviceSelector: AutoDeviceSelector
    private var streamSession: StreamSession?
    private var lastSessionState: StreamSessionState = .stopped

    private var registrationTask: Task<Void, Never>?
    private var devicesTask: Task<Void, Never>?
    private var activeDeviceTask: Task<Void, Never>?

    private var statusListenerToken: AnyListenerToken?
    private var errorListenerToken: AnyListenerToken?
    private var photoDataListenerToken: AnyListenerToken?

    private var pendingPhoneTriggeredCapture: Bool = false
    private var pendingCaptureAfterRegistration: Bool = false
    private var pendingCaptureAfterReady: Bool = false
    private var isStartingStream: Bool = false
    private var stopAfterPhotoTask: Task<Void, Never>?
    private var pendingCaptureTimeoutTask: Task<Void, Never>?

    // MARK: - Image payload optimization (reduces upload + vision latency)

    private func downscaledJPEG(from image: UIImage, maxDimension: CGFloat = 1024, quality: CGFloat = 0.75) -> Data? {
        let maxDim = max(image.size.width, image.size.height)
        if maxDim <= maxDimension {
            return image.jpegData(compressionQuality: quality)
        }

        let scale = maxDimension / maxDim
        let newSize = CGSize(width: max(1, floor(image.size.width * scale)),
                             height: max(1, floor(image.size.height * scale)))
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let scaled = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
        return scaled.jpegData(compressionQuality: quality)
    }

    private func downscaledJPEG(from jpegData: Data, maxDimension: CGFloat = 1024, quality: CGFloat = 0.75) -> Data {
        guard let image = UIImage(data: jpegData) else { return jpegData }
        return downscaledJPEG(from: image, maxDimension: maxDimension, quality: quality) ?? jpegData
    }

    init(wearables: WearablesInterface? = nil, useMock: Bool = true) {
        let resolvedWearables = wearables ?? Wearables.shared
        self._registrationState = Published(initialValue: resolvedWearables.registrationState)
        self._devices = Published(initialValue: resolvedWearables.devices)
        self.wearables = resolvedWearables
        self.useMock = useMock

        self.deviceSelector = AutoDeviceSelector(wearables: resolvedWearables)
        // Match Meta sample defaults for stability/latency (faster connects, fewer bandwidth issues).
        let config = StreamSessionConfig(videoCodec: .raw, resolution: .low, frameRate: 24)
        self.streamSession = StreamSession(streamSessionConfig: config, deviceSelector: deviceSelector)

        observeRegistration()
        observeDevices()
        observeActiveDevice()
        setupListeners()

        AppLogger.info("ApparelViewModel initialized")
    }

    deinit {
        registrationTask?.cancel()
        devicesTask?.cancel()
        activeDeviceTask?.cancel()
        stopAfterPhotoTask?.cancel()
    }

    // MARK: - Registration / Callbacks

    func handleOpenURL(_ url: URL) {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.queryItems?.contains(where: { $0.name == "metaWearablesAction" }) == true
        else { return }

        Task { @MainActor in
            do {
                _ = try await Wearables.shared.handleUrl(url)
                AppLogger.sdk("Handled Meta Wearables callback URL")
            } catch let error as RegistrationError {
                AppLogger.error("Registration error", error: error)
                chatMessages.append(ChatMessage(role: .assistant, text: "Registration error: \(error.description)"))
            } catch {
                AppLogger.error("Unknown registration error", error: error)
                chatMessages.append(ChatMessage(role: .assistant, text: "Registration failed: \(error.localizedDescription)"))
            }
        }
    }

    func connectGlasses() {
        guard registrationState != .registering else { return }
        do {
            try wearables.startRegistration()
            chatMessages.append(ChatMessage(role: .assistant, text: "Opening Meta View to connect your glasses…"))
        } catch {
            AppLogger.error("Failed to start registration", error: error)
            chatMessages.append(ChatMessage(role: .assistant, text: "Could not start registration: \(error.localizedDescription)"))
        }
    }

    // MARK: - Chat

    func sendChat() async {
        let text = chatDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard !isSearching else { return }

        chatDraft = ""
        chatMessages.append(ChatMessage(role: .user, text: text))

        isSearching = true
        defer { isSearching = false }

        do {
            let response: RAGSearchResponse
            if useMock {
                response = try await MockRAGService.shared.searchProduct(fromText: text)
            } else {
                response = try await apiClient.searchText(text, k: 1)
            }
            apply(response: response)
        } catch {
            AppLogger.error("Text search failed", error: error)
            chatMessages.append(ChatMessage(role: .assistant, text: "Search failed: \(error.localizedDescription)"))
        }
    }

    // MARK: - Capture (Glasses)

    func presentCameraOptionsIntro() {
        // Placeholder if you want to add more UI driven messaging later.
    }

    func captureFromGlasses() {
        guard !isSearching else { return }
        pendingPhoneTriggeredCapture = true
        chatMessages.append(ChatMessage(role: .user, text: "What is this?"))
        chatMessages.append(ChatMessage(role: .assistant, text: "Preparing glasses…"))

        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.captureAfterEnsuringReady()
        }
    }

    private func captureAfterEnsuringReady() async {
        // 1) Ensure registered
        if registrationState != .registered {
            pendingCaptureAfterRegistration = true
            connectGlasses()
            return
        }

        // 2) Ensure camera permission (granted via Meta View)
        do {
            let permission = Permission.camera
            let status = try await wearables.checkPermissionStatus(permission)
            if status != .granted {
                let req = try await wearables.requestPermission(permission)
                if req != .granted {
                    chatMessages.append(ChatMessage(role: .assistant, text: "Camera permission denied. Please grant permission in Meta View and try again."))
                    return
                }
            }
        } catch {
            AppLogger.error("Permission error", error: error)
            chatMessages.append(ChatMessage(role: .assistant, text: "Permission error: \(error.localizedDescription)"))
            return
        }

        // 3) Wait for an active device first (matches Meta sample behavior).
        // Starting a stream without an active device commonly yields `.deviceNotConnected`.
        if !hasActiveDevice {
            pendingCaptureAfterReady = true
            chatMessages.append(ChatMessage(role: .assistant, text: "Waiting for glasses to connect…"))
            AppLogger.sdk("Waiting for active device + streaming before capture")

            // Timeout in case we never become ready (no auto-retries).
            pendingCaptureTimeoutTask?.cancel()
            pendingCaptureTimeoutTask = Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard self.pendingCaptureAfterReady else { return }
                if self.hasActiveDevice { return }
                self.pendingCaptureAfterReady = false
                self.chatMessages.append(
                    ChatMessage(
                        role: .assistant,
                        text: "I can’t see the glasses from this app yet. Open Meta View, confirm the glasses are connected, then return here and try again."
                    )
                )
                AppLogger.sdk("Timed out waiting for active device")
            }
            return
        }

        // 4) Start the camera experience and wait for streaming.
        await startStreamingInternal()
        if lastSessionState != .streaming {
            pendingCaptureAfterReady = true
            chatMessages.append(ChatMessage(role: .assistant, text: "Starting glasses camera…"))

            pendingCaptureTimeoutTask?.cancel()
            pendingCaptureTimeoutTask = Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard self.pendingCaptureAfterReady else { return }
                if self.lastSessionState == .streaming { return }
                self.pendingCaptureAfterReady = false
                self.chatMessages.append(
                    ChatMessage(
                        role: .assistant,
                        text: "Glasses camera didn’t start (state: \(self.lastSessionState)). Try opening Meta View once, then retry."
                    )
                )
                AppLogger.sdk("Timed out waiting for streaming")
            }
            return
        }

        fireCapture()
    }

    private func startStreamingInternal() async {
        guard !isStartingStream else { return }
        guard let streamSession else { return }
        if streamSession.state != .stopped { return }
        isStartingStream = true
        defer { isStartingStream = false }
        lastStreamError = ""
        await streamSession.start()
    }

    private func fireCapture() {
        guard let streamSession else { return }
        guard lastSessionState == .streaming else {
            chatMessages.append(ChatMessage(role: .assistant, text: "Glasses stream isn’t active yet. Please try again in a moment."))
            AppLogger.sdk("Skipping capture; session state: \(lastSessionState)")
            return
        }
        AppLogger.info("Triggering capture from glasses...")
        chatMessages.append(ChatMessage(role: .assistant, text: "Taking a photo…"))
        streamSession.capturePhoto(format: .jpeg)
    }

    private func stopSessionSoon() {
        // Keep streaming window as short as possible.
        stopAfterPhotoTask?.cancel()
        stopAfterPhotoTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.streamSession?.stop()
        }
    }

    // MARK: - Capture (iPhone)

    func handleCapturedIPhonePhoto(_ image: UIImage) async {
        guard !isSearching else { return }
        pendingPhoneTriggeredCapture = true

        guard let jpeg = downscaledJPEG(from: image) else {
            chatMessages.append(ChatMessage(role: .assistant, text: "Could not read the photo data."))
            return
        }

        chatMessages.append(ChatMessage(role: .user, text: "What is this?"))
        chatMessages.append(ChatMessage(role: .user, text: "", imageData: jpeg))
        chatMessages.append(ChatMessage(role: .assistant, text: "Got the photo — searching our catalog…"))
        await processImageWithRAG(imageData: jpeg)
    }

    // MARK: - Observers / Listeners

    private func observeRegistration() {
        registrationTask?.cancel()
        registrationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for await state in wearables.registrationStateStream() {
                self.registrationState = state
                AppLogger.sdk("Registration state: \(state)")
                if state == .registered, self.pendingCaptureAfterRegistration {
                    self.pendingCaptureAfterRegistration = false
                    await self.captureAfterEnsuringReady()
                }
            }
        }
    }

    private func observeDevices() {
        devicesTask?.cancel()
        devicesTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for await list in wearables.devicesStream() {
                self.devices = list
            }
        }
    }

    private func observeActiveDevice() {
        activeDeviceTask?.cancel()
        activeDeviceTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for await deviceId in deviceSelector.activeDeviceStream() {
                self.hasActiveDevice = (deviceId != nil)
                if let deviceId, let device = wearables.deviceForIdentifier(deviceId) {
                    AppLogger.sdk("Active device: \(device.nameOrId())")
                } else {
                    AppLogger.sdk("Active device: nil")
                }
                // If we're waiting to capture and just got a device, start streaming.
                if self.hasActiveDevice, self.pendingCaptureAfterReady, self.lastSessionState == .stopped {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        await self.startStreamingInternal()
                    }
                }
            }
        }
    }

    private func setupListeners() {
        statusListenerToken = streamSession?.statePublisher.listen { state in
            Task { @MainActor in
                self.lastSessionState = state
                self.sessionState = state
                AppLogger.sdk("Session state: \(state)")

                // If we were waiting to capture and we just became streaming, fire capture.
                if self.pendingCaptureAfterReady, self.hasActiveDevice, state == .streaming {
                    self.pendingCaptureTimeoutTask?.cancel()
                    self.pendingCaptureTimeoutTask = nil
                    self.pendingCaptureAfterReady = false
                    self.fireCapture()
                }
            }
        }

        errorListenerToken = streamSession?.errorPublisher.listen { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let message = "Stream error: \(error)"
                self.lastStreamError = message
                AppLogger.error(message)
                self.chatMessages.append(ChatMessage(role: .assistant, text: message))

                // If we were waiting to capture, stop waiting and let the user retry manually.
                if self.pendingCaptureAfterReady {
                    self.pendingCaptureTimeoutTask?.cancel()
                    self.pendingCaptureTimeoutTask = nil
                    self.pendingCaptureAfterReady = false
                    self.chatMessages.append(
                        ChatMessage(
                            role: .assistant,
                            text: "Glasses stream failed to start (\(error)). Open Meta View, confirm connection/permissions, then try again."
                        )
                    )
                }
            }
        }

        photoDataListenerToken = streamSession?.photoDataPublisher.listen { [weak self] photoData in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let payload = self.downscaledJPEG(from: photoData.data)

                if self.pendingPhoneTriggeredCapture {
                    self.pendingPhoneTriggeredCapture = false
                } else {
                    self.chatMessages.append(ChatMessage(role: .user, text: "What is this?"))
                }
                self.chatMessages.append(ChatMessage(role: .user, text: "", imageData: payload))
                self.chatMessages.append(ChatMessage(role: .assistant, text: "Got the photo — searching our catalog…"))

                self.stopSessionSoon()
                await self.processImageWithRAG(imageData: payload)
            }
        }
    }

    // MARK: - RAG

    private func processImageWithRAG(imageData: Data) async {
        isSearching = true
        defer { isSearching = false }

        do {
            let response: RAGSearchResponse
            if useMock {
                response = try await MockRAGService.shared.searchProduct(from: imageData)
            } else {
                response = try await apiClient.searchProduct(imageData: imageData)
            }
            apply(response: response)
        } catch {
            AppLogger.error("RAG search failed", error: error)
            chatMessages.append(ChatMessage(role: .assistant, text: "Search failed: \(error.localizedDescription)"))
        }
    }

    private func apply(response: RAGSearchResponse) {
        if response.success, let product = response.product {
            let text = Self.composeConciergeReply(for: product)
            chatMessages.append(
                ChatMessage(
                    role: .assistant,
                    text: text,
                    product: product,
                    reasoning: response.reasoning
                )
            )
            if let spoken = response.spokenOffer, !spoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                OfferAudioNotifier.shared.speakOfferLine(spoken)
            } else {
                OfferAudioNotifier.shared.maybeSpeakOffers(for: product)
            }
            return
        }

        // Allow assistant-only responses (scripted demo, general Q&A) without forcing a product match.
        if let message = response.message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            chatMessages.append(ChatMessage(role: .assistant, text: message))
            return
        } else {
            let fallback = "I couldn’t find a confident match."
            chatMessages.append(
                ChatMessage(
                    role: .assistant,
                    text: "\(fallback) If you tell me the brand, color, and what category it is (shirt, blazer, etc.), I can try again."
                )
            )
        }
    }

    private static func composeConciergeReply(for product: Product) -> String {
        var parts: [String] = []

        // Friendly identification.
        parts.append("Here’s what I found: \(product.name).")

        if let price = product.price {
            parts.append("Price is $\(String(format: "%.2f", price)).")
        }

        if let inStock = product.inStock {
            parts.append(inStock ? "It’s in stock right now." : "It’s out of stock right now.")
        }

        if let offers = product.offers, !offers.isEmpty {
            parts.append("Deal: \(offers[0]).")
        }

        // One helpful follow-up question.
        if (product.sizes?.isEmpty == false) || (product.colors?.isEmpty == false) || (product.material?.isEmpty == false) {
            parts.append("Want sizes/colors or fit details?")
        } else if (product.activeIngredients?.isEmpty == false) || (product.form?.isEmpty == false) || (product.size?.isEmpty == false) {
            parts.append("Want how to use it or key ingredients?")
        } else {
            parts.append("What do you want next—availability, alternatives, or details?")
        }

        return parts.joined(separator: " ")
    }
}
