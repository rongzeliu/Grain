//
//  SoundManager.swift
//  Grain
//

import AVFoundation
import QuartzCore
import os

/// Every sound the app can play. A case whose file isn't in the bundle simply stays silent, so a new sound only
/// needs its case (and file name) here and its file dropped into the Grain folder (.wav, .mp3, .m4a, .aiff, .caf).
enum SoundEffect: String, CaseIterable {
    case pop, tink, thud
    // Seal ritual.
    case counterTick, lidSeal, sealSuccess
    /// The month sticker pressing onto the glass. Silent until a `sticker` sound file is added.
    case stickerSlap
    /// A coin earned (overflow completion, weekly quest, seal bonus). Silent until a `coin` sound file is added.
    case coin
    /// An overflow keepsake vanishing in a puff of smoke.
    case poof
    /// Three takes of a pencil stroke, played in rotation (see `playPencil(pace:)`).
    case pencil1, pencil2, pencil3
    /// A soft page-slide between the onboarding's slides (see `playTransition`).
    case slideWhoosh
    /// A short rush of air as the falling grain reaches speed (see `playAir`).
    case grainAir

    static let pencils: [SoundEffect] = [.pencil1, .pencil2, .pencil3]

    /// Bundle file name (without extension).
    var fileName: String {
        switch self {
        case .counterTick: "click"
        case .lidSeal: "thwop"
        case .sealSuccess: "chime"
        case .stickerSlap: "sticker"
        case .slideWhoosh: "transition"
        case .grainAir: "airwoosh"
        default: rawValue
        }
    }
}

/// Low-latency, polyphonic sound effects on one `AVAudioEngine`. Every file is decoded into RAM once, converted to
/// a single stereo float format, and replayed from that buffer: playback does no disk I/O and allocates nothing.
/// A fixed ring of voices (player → varispeed) lets quick repeats overlap instead of cutting each other off.
final class SoundManager {
    static let shared = SoundManager()

    static let voiceCount = 8
    static let supportedExtensions = ["wav", "aiff", "aif", "caf", "m4a", "mp3"]
    /// Minimum gap between two impact sounds from the same source.
    static let impactCooldown: TimeInterval = 0.1
    /// Minimum gap between any two impact sounds, so a whole pile shifting at once can't become a buzz.
    static let impactGlobalGap: TimeInterval = 0.012

    private let engine = AVAudioEngine()
    /// One format for every buffer and connection; the mixer resamples to whatever the hardware runs at, so a
    /// route change never invalidates the buffers.
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    private var voices: [(player: AVAudioPlayerNode, varispeed: AVAudioUnitVarispeed)] = []
    /// What each voice was last given to play (so `stop(_:)` can cut just those).
    private var voiceEffects: [SoundEffect?] = Array(repeating: nil, count: SoundManager.voiceCount)
    private var nextVoice = 0
    private var lastPencil: SoundEffect?
    private var buffers: [SoundEffect: AVAudioPCMBuffer] = [:]
    private var isPreloaded = false
    private var lastImpact: [AnyHashable: TimeInterval] = [:]
    private var lastAnyImpact: TimeInterval = 0
    private let logger = Logger(subsystem: "robinliu.Grain", category: "Sound")

    /// Silences every sound and keeps the audio engine off. On by default under XCTest, with `GRAIN_MUTE_AUDIO=1`
    /// in the environment, or with the `--mute-audio` launch argument; off for normal launches.
    var isMuted = SoundManager.launchedMuted
    /// Sees every play request, muted or not (tests use it to confirm a sound was asked for while staying silent).
    var onPlayRequest: ((SoundEffect) -> Void)?

    static var launchedMuted: Bool {
        let process = ProcessInfo.processInfo
        return process.environment["XCTestConfigurationFilePath"] != nil
            || process.environment["GRAIN_MUTE_AUDIO"] == "1"
            || process.arguments.contains("--mute-audio")
    }

    private init() {
        for _ in 0..<Self.voiceCount {
            let player = AVAudioPlayerNode()
            let varispeed = AVAudioUnitVarispeed()
            engine.attach(player)
            engine.attach(varispeed)
            engine.connect(player, to: varispeed, format: format)
            engine.connect(varispeed, to: engine.mainMixerNode, format: format)
            voices.append((player, varispeed))
        }
        engine.prepare()
        // A device or route change stops the engine; start it again (the graph and buffers stay valid).
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartEngine() }
        }
    }

    /// Sounds that are decoded and ready (the rest aren't bundled yet).
    var loadedEffects: [SoundEffect] { SoundEffect.allCases.filter { buffers[$0] != nil } }
    var isEngineRunning: Bool { engine.isRunning }

    // MARK: - Loading

    /// Decodes every bundled sound once. Cheap to call again; call it early so the first sound has no latency.
    func preloadAll() {
        guard !isPreloaded else { return }
        isPreloaded = true
        for effect in SoundEffect.allCases {
            guard let url = Self.url(for: effect) else { continue }  // not shipped yet: stays silent
            do {
                buffers[effect] = try decode(url)
            } catch {
                logger.error("Could not load sound \(effect.fileName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        if !isMuted { startEngineIfNeeded() }
        logger.info("Preloaded \(self.buffers.count) sounds.")
    }

    private static func url(for effect: SoundEffect) -> URL? {
        for ext in supportedExtensions {
            if let url = Bundle.main.url(forResource: effect.fileName, withExtension: ext) { return url }
        }
        return nil
    }

    /// Reads a whole file and converts it to the engine format (sample rate, channel count, float layout).
    private func decode(_ url: URL) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: url)
        let source = file.processingFormat
        guard let raw = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try file.read(into: raw)
        if source == format { return raw }

        guard let converter = AVAudioConverter(from: source, to: format) else { throw CocoaError(.fileReadUnsupportedScheme) }
        if source.channelCount == 1 { converter.channelMap = [0, 0] }  // mono to both ears
        let ratio = format.sampleRate / source.sampleRate
        let capacity = AVAudioFrameCount(Double(raw.frameLength) * ratio) + 1024
        guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var consumed = false
        var conversionError: NSError?
        let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
            if consumed {
                inputStatus.pointee = .endOfStream
                return nil
            }
            consumed = true
            inputStatus.pointee = .haveData
            return raw
        }
        if status == .error { throw conversionError ?? CocoaError(.fileReadCorruptFile) }
        return converted
    }

    // MARK: - Playback

    /// Plays a preloaded sound on the next voice. `pitchVariation` (e.g. 0.06) nudges the playback rate by up to
    /// ±that fraction, so rapid repeats sound organic. Silent if the sound isn't bundled.
    /// `rate` shifts pitch on purpose (0.94 is a touch lower and fuller).
    func play(_ effect: SoundEffect, volume: Float = 1, pitchVariation: Float = 0, rate: Float = 1) {
        onPlayRequest?(effect)
        guard !isMuted else { return }
        if !isPreloaded { preloadAll() }
        guard let buffer = buffers[effect], volume > 0 else { return }
        startEngineIfNeeded()
        guard engine.isRunning else { return }

        let voice = voices[nextVoice]
        voiceEffects[nextVoice] = effect
        nextVoice = (nextVoice + 1) % voices.count
        voice.player.volume = min(max(volume, 0), 1)
        let jitter = pitchVariation > 0 ? Float.random(in: -pitchVariation...pitchVariation) : 0
        voice.varispeed.rate = min(max(rate + jitter, 0.5), 2)
        voice.player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !voice.player.isPlaying { voice.player.play() }
    }

    /// One pencil stroke: the next of the three takes, never the one just played. `pace` (0 calm … 1 brisk) sets
    /// its rate and pitch, a touch faster and higher for quick strokes, slower and lower for unhurried ones, with
    /// a little variation on top.
    func playPencil(pace: Double, volume: Float = 0.4) {
        let choices = SoundEffect.pencils.filter { $0 != lastPencil }
        guard let take = choices.randomElement() else { return }
        lastPencil = take
        let pace = Float(min(max(pace, 0), 1))
        play(take, volume: volume * (0.85 + 0.15 * pace), pitchVariation: 0.025, rate: 0.9 + 0.2 * pace)
    }

    /// The page-slide between onboarding slides: soft and low, a shade deeper going back. Any earlier one still
    /// sounding is cut first, so quick clicks never stack.
    func playTransition(forward: Bool = true) {
        stop([.slideWhoosh])
        play(.slideWhoosh, volume: 0.2, pitchVariation: 0.02, rate: forward ? 1 : 0.94)
    }

    /// The falling grain's rush of air: understated, under the tinks. `intensity` (0 … 1) is how fast it's going
    /// when the rush peaks: a little louder and brighter for a faster fall.
    func playAir(intensity: Double) {
        stop([.grainAir])
        let intensity = Float(min(max(intensity, 0), 1))
        play(.grainAir, volume: 0.12 + 0.1 * intensity, pitchVariation: 0.02, rate: 0.92 + 0.12 * intensity)
    }

    /// Cuts off any of `effects` still sounding (the voices stay ready for the next sound).
    func stop(_ effects: [SoundEffect]) {
        guard engine.isRunning else { return }
        for (index, voice) in voices.enumerated() {
            guard let effect = voiceEffects[index], effects.contains(effect) else { continue }
            voice.player.stop()
            voice.player.play()
            voiceEffects[index] = nil
        }
    }

    /// The overflow keepsake's smoke puff, a little different each time.
    func playPoof() { play(.poof, volume: 0.6, pitchVariation: 0.04) }

    /// A coin landing in the counter.
    func playCoin() { play(.coin, volume: 0.5, pitchVariation: 0.03) }

    /// For physics contacts: at most one sound per `source` every `impactCooldown`, louder for harder hits.
    /// `speed` and `fullVolumeSpeed` share units (e.g. cm/s); hits below `minimumSpeed` make no sound.
    func playImpact(_ effect: SoundEffect, source: AnyHashable, speed: Float, fullVolumeSpeed: Float,
                    minimumSpeed: Float = 0, maxVolume: Float = 1) {
        guard !isMuted, speed > minimumSpeed, fullVolumeSpeed > 0 else { return }
        let now = CACurrentMediaTime()
        if let last = lastImpact[source], now - last < Self.impactCooldown { return }
        guard now - lastAnyImpact >= Self.impactGlobalGap else { return }
        lastImpact[source] = now
        lastAnyImpact = now
        if lastImpact.count > 256 { lastImpact = lastImpact.filter { now - $0.value < 1 } }
        let strength = min(speed / fullVolumeSpeed, 1)
        play(effect, volume: maxVolume * strength * strength, pitchVariation: 0.05)  // squared: soft taps stay soft
    }

    // MARK: - Engine

    private func startEngineIfNeeded() {
        guard !isMuted, !engine.isRunning else { return }
        do {
            try engine.start()
            // Start every voice now (idle until a buffer is scheduled): starting a player node costs several ms,
            // which would otherwise land on the first sound each voice plays.
            for voice in voices { voice.player.play() }
        } catch {
            logger.error("Audio engine failed to start: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func restartEngine() {
        engine.stop()
        nextVoice = 0
        startEngineIfNeeded()
    }
}
