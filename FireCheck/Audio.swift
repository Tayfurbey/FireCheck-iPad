import AVFoundation

/// Ses kaydı ve oynatma
@MainActor
final class AudioEngine: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    @Published private(set) var recording: Recording?
    @Published private(set) var playing: Recording?
    @Published private(set) var isPlaying = false
    @Published private(set) var time: Double = 0
    @Published var rate: Float = 1 { didSet { if isPlaying { player?.rate = rate } } }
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
        var rec = Recording(name: name, start: Date(), duration: 0)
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
    }

    func stopRecording() {
        guard let r = recorder, var rec = recording else { return }
        rec.duration = r.currentTime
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

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor in self.stopRecording() }
    }
}

func clock(_ t: Double) -> String {
    let s = max(0, Int(t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
