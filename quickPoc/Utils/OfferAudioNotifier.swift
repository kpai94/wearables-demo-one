import Foundation
import AVFoundation

/// Speaks an alert only when an offer matches certain discount percentages (e.g., 5% or 10% off).
@MainActor
final class OfferAudioNotifier {
    static let shared = OfferAudioNotifier()

    private enum Config {
        /// Configure accent/voice via `Info.plist`.
        ///
        /// Examples:
        /// - "en-US" (US English)
        /// - "en-GB" (UK English)
        /// - "en-IN" (India English)
        /// - "en-AU" (Australia English)
        static var voiceLanguage: String {
            (Bundle.main.object(forInfoDictionaryKey: "PUREGREENS_TTS_VOICE_LANGUAGE") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .nonEmptyString
                ?? Locale.current.language.languageCode?.identifier
                ?? "en-US"
        }

        /// Slightly slower than default feels more “human”.
        static var rate: Float {
            let raw = Bundle.main.object(forInfoDictionaryKey: "PUREGREENS_TTS_RATE") as? NSNumber
            let value = raw?.floatValue ?? AVSpeechUtteranceDefaultSpeechRate * 0.92
            return min(max(value, 0.35), 0.65)
        }

        /// 1.0 is neutral. Lower is deeper, higher is brighter.
        static var pitch: Float {
            let raw = Bundle.main.object(forInfoDictionaryKey: "PUREGREENS_TTS_PITCH") as? NSNumber
            let value = raw?.floatValue ?? 1.02
            return min(max(value, 0.5), 2.0)
        }
    }

    /// Only speak when offers include one of these exact percents.
    var allowedPercents: Set<Int> = [5, 10]

    /// Enable/disable speaking entirely.
    var isEnabled: Bool = true

    private let synthesizer = AVSpeechSynthesizer()
    private var didPrepareAudioSession: Bool = false
    private var cachedVoice: AVSpeechSynthesisVoice?

    private init() {}

    func speakOfferLine(_ text: String) {
        guard isEnabled else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        prepareAudioSessionIfNeeded()
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = preferredVoice()
        utterance.rate = Config.rate
        utterance.pitchMultiplier = Config.pitch
        utterance.volume = 0.95
        utterance.preUtteranceDelay = 0.05
        synthesizer.speak(utterance)
    }

    func maybeSpeakOffers(for product: Product) {
        guard isEnabled else { return }
        guard let offers = product.offers, !offers.isEmpty else { return }

        let matched = offers.compactMap { offer -> (percent: Int, text: String)? in
            guard let pct = Self.extractPercentOff(from: offer) else { return nil }
            guard allowedPercents.contains(pct) else { return nil }
            return (pct, offer)
        }

        guard let first = matched.first else { return }

        prepareAudioSessionIfNeeded()

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        let message = Self.composeOfferLine(percent: first.percent, productName: product.name)
        let utterance = AVSpeechUtterance(string: message)
        utterance.voice = preferredVoice()
        utterance.rate = Config.rate
        utterance.pitchMultiplier = Config.pitch
        utterance.volume = 0.95
        utterance.preUtteranceDelay = 0.05
        synthesizer.speak(utterance)
    }

    private func prepareAudioSessionIfNeeded() {
        guard !didPrepareAudioSession else { return }
        didPrepareAudioSession = true
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playback,
                mode: .spokenAudio,
                options: [.duckOthers, .allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker]
            )
            try session.setActive(true)
        } catch {
            AppLogger.error("Failed to configure audio session for offer alerts", error: error)
        }
    }

    private func preferredVoice() -> AVSpeechSynthesisVoice? {
        if let cachedVoice { return cachedVoice }

        let lang = Config.voiceLanguage
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == lang }

        // Prefer higher-quality voices if available.
        let chosen = candidates.sorted { lhs, rhs in
            (lhs.quality.rawValue, lhs.name) > (rhs.quality.rawValue, rhs.name)
        }.first ?? AVSpeechSynthesisVoice(language: lang)

        cachedVoice = chosen
        return chosen
    }

    private static func composeOfferLine(percent: Int, productName: String) -> String {
        // More “organic” than a notification-style fragment.
        if percent >= 10 {
            return "Good news — there’s \(percent) percent off on \(productName). Want me to share the offer details?"
        }
        return "Heads up — \(percent) percent off on \(productName) right now. Want the details?"
    }

    private static func extractPercentOff(from text: String) -> Int? {
        let pattern = #"(?i)\b(\d{1,2})\s*%\s*off\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        guard match.numberOfRanges >= 2 else { return nil }
        guard let r = Range(match.range(at: 1), in: text) else { return nil }
        return Int(text[r])
    }
}

private extension String {
    var nonEmptyString: String? {
        let s = trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}
