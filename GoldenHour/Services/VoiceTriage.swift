import AVFoundation
import Foundation
import FoundationModels
import Speech

// Voice triage: the crew describes the case out loud; on-device speech recognition transcribes
// it and Apple Intelligence (the on-device Foundation Model) turns it into triage fields.
// Nothing leaves the device.

// MARK: - What the model fills in

@Generable(description: "Triage details taken from a paramedic's spoken description of an emergency")
nonisolated struct SpokenTriage {
    @Guide(description: "The main emergency. Use notMentioned if it is not clear.")
    var emergency: SpokenEmergency
    @Guide(description: "Child (under 16), adult, or elderly (65 or older). unknown if not said.")
    var ageGroup: SpokenAge
    @Guide(description: "The patient's sex, or unknown if not said.")
    var sex: SpokenSex
    @Guide(description: "True only if the patient is unconscious, unresponsive or not responding.")
    var unresponsive: Bool
    @Guide(description: "True only if major or uncontrolled bleeding is mentioned.")
    var severeBleeding: Bool
    @Guide(description: "True only if a head injury is mentioned.")
    var headInjury: Bool
    @Guide(description: "True only if a pregnancy under 37 weeks is mentioned.")
    var preterm: Bool
    @Guide(description: "True only if a government, municipal or public hospital is requested.")
    var prefersGovernmentHospital: Bool
    @Guide(description: "The neighbourhood or place name for the pickup, exactly as spoken, or an empty string.")
    var pickupArea: String
}

@Generable
nonisolated enum SpokenEmergency {
    case cardiacOrChestPain, stroke, majorTrauma, obstetric, paediatric, burns, respiratory, poisoningOrSnakebite, otherCritical, notMentioned
}

@Generable
nonisolated enum SpokenAge { case child, adult, elderly, unknown }

@Generable
nonisolated enum SpokenSex { case male, female, unknown }

// MARK: - Session

@Observable
final class VoiceTriage {
    enum Phase: Equatable { case idle, preparing, listening, thinking, done, failed(String) }

    var phase: Phase = .idle
    /// Confirmed words, and the words still being recognised.
    var finalized = ""
    var volatile = ""
    /// Microphone level, 0…1, smoothed for the waveform.
    var level: Double = 0
    /// What was filled in, for the confirmation.
    var filled: [String] = []
    var usedAppleIntelligence = true

    var transcript: String { (finalized + volatile).trimmingCharacters(in: .whitespacesAndNewlines) }
    var isActive: Bool { phase != .idle }

    static var appleIntelligenceAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    @ObservationIgnored private var capture: AudioCapture?
    @ObservationIgnored private var analyzer: SpeechAnalyzer?
    @ObservationIgnored private var resultsTask: Task<Void, Never>?
    @ObservationIgnored private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    /// Ends the session on its own after a pause, once something has been said.
    @ObservationIgnored private var silenceTask: Task<Void, Never>?
    @ObservationIgnored private var lastHeard = Date.now
    @ObservationIgnored private var lastTranscript = ""

    // MARK: Listen

    /// - Parameter crew: when given, listening stops by itself after a short pause and the case is filled in.
    func start(autoFinishing crew: CrewSession? = nil) async {
        guard phase == .idle || phase == .done || isFailed else { return }
        dismissTask?.cancel()
        finalized = ""
        volatile = ""
        filled = []
        level = 0
        phase = .preparing

        guard await AVAudioApplication.requestRecordPermission() else {
            return fail("Microphone access is off. Turn it on in Settings to describe the case by voice.")
        }
        guard SpeechTranscriber.isAvailable else {
            return fail("On-device speech recognition isn't available on this device.")
        }
        do {
            var locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-IN"))
            if locale == nil { locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) }
            let transcriberLocale = locale ?? Locale(identifier: "en-US")
            let transcriber = SpeechTranscriber(locale: transcriberLocale, preset: .progressiveTranscription)
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await request.downloadAndInstall()
            }
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                return fail("The microphone format isn't supported.")
            }
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            try await analyzer.prepareToAnalyze(in: format)
            let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
            self.continuation = continuation
            self.analyzer = analyzer

            resultsTask = Task { [weak self] in
                do {
                    for try await result in transcriber.results {
                        let text = String(result.text.characters)
                        guard let self else { return }
                        if result.isFinal {
                            self.finalized += text
                            self.volatile = ""
                        } else {
                            self.volatile = text
                        }
                    }
                } catch {}
            }
            try await analyzer.start(inputSequence: stream)

            capture = try AudioCapture(target: format, continuation: continuation) { [weak self] value in
                Task { @MainActor in
                    guard let self else { return }
                    self.level = self.level * 0.55 + value * 0.45
                }
            }
            phase = .listening
            lastHeard = .now
            lastTranscript = ""
            if let crew { watchForPause(then: crew) }
        } catch {
            teardown()
            fail("Couldn't start listening: \(error.localizedDescription)")
        }
    }

    /// Stops listening, then reads the description and fills in the case.
    func finish(applyingTo crew: CrewSession) async {
        guard phase == .listening else { return }
        capture?.stop()
        capture = nil
        continuation?.finish()
        continuation = nil
        level = 0
        phase = .thinking
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        await resultsTask?.value
        resultsTask = nil
        analyzer = nil

        let text = transcript
        guard !text.isEmpty else { return fail("I didn't catch that. Try again, a little closer to the iPad.") }

        let triage: SpokenTriage
        if Self.appleIntelligenceAvailable {
            do {
                let session = LanguageModelSession(instructions: """
                    You help an ambulance crew in Mumbai fill in a triage form from what they say out loud. \
                    Extract only what is actually said. Never guess: when something isn't mentioned, use \
                    notMentioned or unknown, and false for yes/no fields.
                    """)
                triage = try await session.respond(to: text, generating: SpokenTriage.self).content
                usedAppleIntelligence = true
            } catch {
                triage = KeywordTriage.parse(text)
                usedAppleIntelligence = false
            }
        } else {
            triage = KeywordTriage.parse(text)
            usedAppleIntelligence = false
        }
        apply(triage, to: crew)
    }

    /// Finishes after about two seconds without speech or new words, once there is a transcript.
    private func watchForPause(then crew: CrewSession) {
        silenceTask?.cancel()
        silenceTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.phase == .listening else { return }
                let words = self.transcript
                if self.level > 0.08 || words != self.lastTranscript {
                    self.lastHeard = .now
                    self.lastTranscript = words
                } else if !words.isEmpty, Date.now.timeIntervalSince(self.lastHeard) > 2.0 {
                    await self.finish(applyingTo: crew)
                    return
                }
            }
        }
    }

    func cancel() {
        teardown()
        phase = .idle
    }

    func dismiss() {
        dismissTask?.cancel()
        phase = .idle
    }

    private var isFailed: Bool { if case .failed = phase { return true }; return false }

    private func fail(_ message: String) {
        teardown()
        phase = .failed(message)
    }

    private func teardown() {
        silenceTask?.cancel()
        silenceTask = nil
        capture?.stop()
        capture = nil
        continuation?.finish()
        continuation = nil
        resultsTask?.cancel()
        resultsTask = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
        level = 0
    }

    // MARK: Apply

    private func apply(_ t: SpokenTriage, to crew: CrewSession) {
        var items: [String] = []
        if let condition = t.emergency.condition {
            crew.choose(condition)
            items.append(condition.title)
        }
        switch t.ageGroup {
        case .child: crew.modifiers.age = .child; items.append("Child")
        case .adult: crew.modifiers.age = .adult; items.append("Adult")
        case .elderly: crew.modifiers.age = .elderly; items.append("65+")
        case .unknown: break
        }
        switch t.sex {
        case .male: crew.modifiers.sex = .male; items.append("Male")
        case .female: crew.modifiers.sex = .female; items.append("Female")
        case .unknown: break
        }
        if t.unresponsive { crew.modifiers.conscious = false; items.append("Unresponsive") }
        if t.severeBleeding { crew.modifiers.severeBleeding = true; items.append("Severe bleeding") }
        if t.headInjury { crew.modifiers.headInjury = true; items.append("Head injury") }
        if t.preterm { crew.modifiers.preterm = true; items.append("Preterm") }
        if t.prefersGovernmentHospital { crew.modifiers.preferGovernment = true; items.append("Government care") }
        if let preset = Self.matchPickup(t.pickupArea) {
            crew.setIncident(preset.coordinate, name: preset.name)
            items.append(preset.name)
        }

        guard !items.isEmpty else {
            return fail("I couldn't find the emergency in that. Try something like “chest pain, 55-year-old man, unresponsive”.")
        }
        filled = items
        phase = .done
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled, self?.phase == .done else { return }
            self?.phase = .idle
        }
    }

    private static func matchPickup(_ spoken: String) -> IncidentPreset? {
        let s = spoken.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 3 else { return nil }
        return MumbaiData.incidentPresets.first { p in
            let base = p.name.lowercased().components(separatedBy: " (").first ?? p.name.lowercased()
            return s.contains(base) || base.contains(s)
        }
    }
}

private extension SpokenEmergency {
    var condition: EmergencyCondition? {
        switch self {
        case .cardiacOrChestPain: .cardiac
        case .stroke: .stroke
        case .majorTrauma: .trauma
        case .obstetric: .obstetric
        case .paediatric: .paediatric
        case .burns: .burns
        case .respiratory: .respiratory
        case .poisoningOrSnakebite: .poisoning
        case .otherCritical: .other
        case .notMentioned: nil
        }
    }
}

// MARK: - Fallback

/// Used only when Apple Intelligence is off or unavailable: plain keyword matching.
private enum KeywordTriage {
    static func parse(_ text: String) -> SpokenTriage {
        let t = text.lowercased()
        func has(_ words: String...) -> Bool { words.contains { t.contains($0) } }

        let emergency: SpokenEmergency =
            has("chest pain", "heart attack", "cardiac", "stemi") ? .cardiacOrChestPain :
            has("stroke", "slurred", "face droop", "weakness on one side") ? .stroke :
            has("burn") ? .burns :
            has("pregnan", "labour", "labor", "delivery") ? .obstetric :
            has("snake", "poison", "overdose") ? .poisoningOrSnakebite :
            has("breath", "asthma", "respiratory") ? .respiratory :
            has("accident", "fall", "fell", "crash", "trauma", "assault") ? .majorTrauma :
            has("child", "baby", "infant") ? .paediatric : .notMentioned

        let age: SpokenAge = has("child", "boy", "girl", "baby", "infant", "kid") ? .child :
            has("elderly", "old man", "old woman", "aged", "senior") ? .elderly :
            has("man", "woman", "adult", "year old", "year-old") ? .adult : .unknown
        let sex: SpokenSex = has("woman", "female", "lady", "girl", "she ", "her ") ? .female :
            has("man", "male", "boy", "he ", "his ") ? .male : .unknown

        return SpokenTriage(emergency: emergency, ageGroup: age, sex: sex,
                            unresponsive: has("unresponsive", "unconscious", "not responding"),
                            severeBleeding: has("bleeding heavily", "severe bleeding", "lot of blood", "bleeding a lot"),
                            headInjury: has("head injury", "hit his head", "hit her head", "head wound"),
                            preterm: has("preterm", "premature"),
                            prefersGovernmentHospital: has("government", "municipal", "civil hospital", "public hospital"),
                            pickupArea: "")
    }
}

// MARK: - Microphone

/// Captures microphone audio, converts it to the analyzer's format and reports its level.
/// Runs on the audio thread, outside the main actor.
nonisolated final class AudioCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()

    init(target: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation,
         level: @escaping @Sendable (Double) -> Void) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        let converter = inFormat == target ? nil : AVAudioConverter(from: inFormat, to: target)

        input.installTap(onBus: 0, bufferSize: 1024, format: inFormat) { buffer, _ in
            level(Self.level(of: buffer))
            if let converter {
                if let out = Self.convert(buffer, with: converter, to: target) {
                    continuation.yield(AnalyzerInput(buffer: out))
                }
            } else {
                continuation.yield(AnalyzerInput(buffer: buffer))
            }
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && out.frameLength > 0 ? out : nil
    }

    /// Loudness mapped from −50…0 dB to 0…1.
    private static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(n))
        let db = 20 * log10(max(rms, 0.000_01))
        return Double(min(1, max(0, (db + 50) / 50)))
    }
}
