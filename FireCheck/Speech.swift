import AVFoundation
import Speech

/// Ses kaydını yazıya döker. Uzun kayıtlar 50 saniyelik parçalara bölünür.
@MainActor
final class Transcriber: ObservableObject {
    @Published private(set) var busy: UUID?
    @Published private(set) var progress = 0.0
    private var cancelled = false

    private static var recognizer: SFSpeechRecognizer? { SFSpeechRecognizer(locale: Locale(identifier: "tr-TR")) ?? SFSpeechRecognizer() }
    /// false ise ses Apple'ın sunucusuna gönderilir; önce kullanıcıya sorulur
    static var onDevice: Bool { recognizer?.supportsOnDeviceRecognition ?? false }

    func cancel() { cancelled = true }

    /// `complete` false: kullanıcı yarıda durdurdu
    func run(_ r: Recording, url: URL) async throws -> (lines: [TranscriptLine], complete: Bool) {
        let auth = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard auth == .authorized else { throw Self.fail("Konuşma tanıma izni kapalı. Ayarlar → Fire Check'ten aç.") }
        guard let rec = Self.recognizer, rec.isAvailable else { throw Self.fail("Konuşma tanıma şu an kullanılamıyor.") }
        busy = r.id
        progress = 0
        cancelled = false
        defer { busy = nil }
        let asset = AVURLAsset(url: url)
        let total = try await asset.load(.duration).seconds
        var out: [TranscriptLine] = [], at = 0.0
        while at < total, !cancelled {
            let len = min(50, total - at)
            let part = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: part) }
            guard let e = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw Self.fail("Ses parçası hazırlanamadı.") }
            e.outputURL = part
            e.outputFileType = .m4a
            e.timeRange = CMTimeRange(start: CMTime(seconds: at, preferredTimescale: 600), duration: CMTime(seconds: len, preferredTimescale: 600))
            await e.export()
            guard e.status == .completed else { throw e.error ?? Self.fail("Ses parçası hazırlanamadı.") }
            for l in try await Self.recognize(part, rec) { out.append(TranscriptLine(time: l.time + at, text: l.text)) }
            at += len
            progress = at / max(total, 0.1)
        }
        if out.isEmpty, !cancelled { throw Self.fail("Kayıtta anlaşılır konuşma bulunamadı.") }
        return (out, at >= total)
    }

    private static func fail(_ t: String) -> NSError { NSError(domain: "FireCheck", code: 3, userInfo: [NSLocalizedDescriptionKey: t]) }

    private static func recognize(_ url: URL, _ rec: SFSpeechRecognizer) async throws -> [TranscriptLine] {
        let req = SFSpeechURLRecognitionRequest(url: url)
        req.shouldReportPartialResults = false
        req.requiresOnDeviceRecognition = rec.supportsOnDeviceRecognition
        req.addsPunctuation = true
        return try await withCheckedThrowingContinuation { c in
            var finished = false
            rec.recognitionTask(with: req) { res, err in
                guard !finished else { return }
                if let res, res.isFinal {
                    finished = true
                    c.resume(returning: lines(res.bestTranscription.segments.map { ($0.timestamp, $0.duration, $0.substring) }))
                } else if let err {
                    finished = true
                    // 1110: bu parçada konuşma yok
                    if (err as NSError).code == 1110 { c.resume(returning: []) } else { c.resume(throwing: err) }
                }
            }
        }
    }

    /// Duraklamalarda ya da 12 saniyede bir yeni satır
    nonisolated static func lines(_ segs: [(TimeInterval, TimeInterval, String)]) -> [TranscriptLine] {
        var out: [TranscriptLine] = [], end = 0.0
        for (t, d, s) in segs {
            if let l = out.last, t - end < 1.2, t - l.time < 12 { out[out.count - 1].text += " " + s } else { out.append(TranscriptLine(time: t, text: s)) }
            end = t + d
        }
        return out
    }
}

/// Metni sesli okur
@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    @Published private(set) var speaking = false
    private let synth = AVSpeechSynthesizer()
    override init() { super.init(); synth.delegate = self }

    func toggle(_ text: String) {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate); speaking = false; return }
        guard !text.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        let u = AVSpeechUtterance(string: text)
        // Metnin diline uygun ses
        let lang = NSLinguisticTagger.dominantLanguage(for: text) ?? "tr"
        u.voice = AVSpeechSynthesisVoice(language: lang == "tr" ? "tr-TR" : lang == "en" ? "en-US" : lang)
        synth.speak(u)
        speaking = true
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.speaking = false } }
}
