import AVFoundation

/// Ses kaydı ve oynatma
@MainActor
final class AudioEngine: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    @Published private(set) var recording: Recording?
    @Published private(set) var playing: Recording?
    @Published private(set) var isPlaying = false
    @Published private(set) var time: Double = 0
    @Published var rate: Float = 1 { didSet { if isPlaying { player?.rate = rate } } }
    /// Kayıt dosyası açılır açılmaz: not, kayıt sürerken de onu bilir
    var onStart: ((Recording) -> Void)?
    var onFinish: ((Recording) -> Void)?
    var onTick: (() -> Void)?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
    }

    /// Telefon/FaceTime araması gibi kesintide kaydı kaybetmemek için kaydedip bitirir
    @objc nonisolated private func interrupted(_ n: Notification) {
        guard let v = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: v) == .began else { return }
        Task { @MainActor in self.stopRecording(); self.pause() }
    }

    func startRecording(in dir: URL, name: String) async throws {
        let ok = await withCheckedContinuation { c in
            AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) }
        }
        guard ok else {
            throw NSError(domain: "FireCheck", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "Mikrofon izni kapalı. Ayarlar → Fire Check → Mikrofon'dan aç."])
        }
        closePlayer()
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try s.setActive(true)
        // m4a'nın dizini en sona yazılır; uygulama kapanırsa dosya açılmaz. ADTS (.aac) her an okunabilir,
        // kayıt bitince m4a'ya çevrilir.
        var rec = Recording(name: name, start: Date(), duration: 0, ext: Recording.rawExt)
        let r = try AVAudioRecorder(url: dir.appendingPathComponent(rec.file), settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64000])
        r.delegate = self
        guard r.record() else {
            throw NSError(domain: "FireCheck", code: 2, userInfo: [NSLocalizedDescriptionKey: "Ses kaydı başlatılamadı."])
        }
        rec.start = Date()
        recorder = r
        recording = rec
        time = 0
        startTimer()
        onStart?(rec)
    }

    func stopRecording() {
        guard let r = recorder, var rec = recording else { return }
        // Disk dolunca kaydedici kendisi durur ve süresi sıfırlanır
        rec.duration = max(r.currentTime, time)
        recorder = nil
        recording = nil
        stopTimer()
        r.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        onFinish?(rec)
    }

    func play(_ rec: Recording, in dir: URL) throws {
        if playing?.id != rec.id {
            closePlayer()
            try AVAudioSession.sharedInstance().setCategory(.playback)
            let p = try AVAudioPlayer(contentsOf: dir.appendingPathComponent(rec.file))
            p.enableRate = true
            p.delegate = self
            player = p
            playing = rec
            time = 0
        }
        try AVAudioSession.sharedInstance().setActive(true)
        player?.play()
        player?.rate = rate
        isPlaying = true
        startTimer()
    }

    func pause() {
        guard player != nil else { return }
        player?.pause()
        isPlaying = false
        stopTimer()
    }

    func seek(_ t: Double) {
        guard let p = player else { return }
        p.currentTime = min(max(0, t), max(0, p.duration - 0.05))
        time = p.currentTime
        onTick?()
    }

    func closePlayer() {
        player?.stop()
        player = nil
        playing = nil
        isPlaying = false
        if recorder == nil { stopTimer(); time = 0 }
    }

    private func startTimer() {
        stopTimer()
        let t = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let r = self.recorder { self.time = r.currentTime } else if let p = self.player, self.isPlaying { self.time = p.currentTime }
                self.onTick?()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() { timer?.invalidate(); timer = nil }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
            self.stopTimer()
            self.time = self.playing?.duration ?? 0
            self.onTick?()
        }
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let id = ObjectIdentifier(recorder)
        Task { @MainActor in if let r = self.recorder, ObjectIdentifier(r) == id { self.stopRecording() } }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor in self.stopRecording() }
    }
}

extension AudioEngine {
    /// Ham kaydı m4a'ya çevirir. Süre 0 ise dosyada ses yok; `packed` false ise ham dosya kullanılmaya devam eder.
    nonisolated static func pack(_ src: URL, to dst: URL) async -> (duration: Double, packed: Bool) {
        let asset = AVURLAsset(url: src, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let t = try? await asset.load(.duration), t.seconds.isFinite, t.seconds > 0 else { return (0, false) }
        let total = t.seconds, tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: tmp) }
        for preset in [AVAssetExportPresetPassthrough, AVAssetExportPresetAppleM4A] {
            try? FileManager.default.removeItem(at: tmp)
            guard let e = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            e.outputURL = tmp
            e.outputFileType = .m4a
            await e.export()
            // Eksik çevrilmiş ses asıl kaydın yerine geçmesin
            guard e.status == .completed, let p = try? AVAudioPlayer(contentsOf: tmp), abs(p.duration - total) < 1 else { continue }
            do {
                try? FileManager.default.removeItem(at: dst)
                try FileManager.default.moveItem(at: tmp, to: dst)
                return (total, true)
            } catch { return (total, false) }
        }
        return (total, false)
    }
}

func clock(_ t: Double) -> String {
    let s = max(0, Int(t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
