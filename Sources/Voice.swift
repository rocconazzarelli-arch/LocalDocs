import Foundation
import AVFoundation
import AppKit

@MainActor final class VoiceController: NSObject, ObservableObject, AVAudioRecorderDelegate, AVSpeechSynthesizerDelegate {
    @Published var recording = false
    @Published var transcribing = false
    @Published var speaking = false
    @Published var seconds = 0
    @Published var level: Float = 0
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private let synthesizer = AVSpeechSynthesizer()
    private var audioURL: URL?
    private var transcriptionTask: Task<Void,Never>?
    var onTranscript: ((String) -> Void)?
    var onError: ((String) -> Void)?
    override init() { super.init(); synthesizer.delegate = self }
    static var binary: URL { Bundle.main.url(forResource:"whisper-cli",withExtension:nil,subdirectory:"bin") ?? URL(fileURLWithPath:"/opt/homebrew/bin/whisper-cli") }
    static var ready: Bool { FileManager.default.isExecutableFile(atPath:binary.path) && FileManager.default.fileExists(atPath:Paths.model.path) }
    func start(language: String) async {
        guard !recording && !transcribing else { return }
        guard Self.ready else { onError?("Il motore locale Whisper o il suo modello non è disponibile. Il modello deve trovarsi nella cartella dati di LocalDocs."); return }
        let granted = await AVCaptureDevice.requestAccess(for:.audio)
        guard granted else { onError?("Abilita LocalDocs in Impostazioni di Sistema → Privacy e sicurezza → Microfono, poi riprova."); return }
        stopSpeaking()
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("LocalDesk-\(UUID().uuidString).wav")
            let settings: [String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM, AVSampleRateKey:16000.0, AVNumberOfChannelsKey:1, AVLinearPCMBitDepthKey:16, AVLinearPCMIsFloatKey:false, AVLinearPCMIsBigEndianKey:false]
            let r = try AVAudioRecorder(url:url,settings:settings); r.delegate = self; r.isMeteringEnabled = true
            guard r.prepareToRecord(), r.record() else { throw DeskError.message("Non riesco ad avviare il microfono. Controlla il dispositivo di ingresso nelle impostazioni Audio.") }
            recorder = r; audioURL = url; seconds = 0; recording = true
            timer = Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let r = self.recorder else { return }; r.updateMeters()
                    self.level = max(0,min(1,(r.averagePower(forChannel:0)+55)/55)); self.seconds = Int(r.currentTime)
                    if r.currentTime >= 120 { self.finish(language:language) }
                }
            }
        } catch { onError?(error.localizedDescription) }
    }
    func finish(language: String) {
        guard recording, let url = audioURL else { return }
        recorder?.stop(); recorder = nil; timer?.invalidate(); timer = nil; recording = false; transcribing = true; level = 0
        let binary = Self.binary
        transcriptionTask = Task { [weak self] in
            do {
                let text = try await Task.detached(priority:.userInitiated) { try VoiceController.transcribe(url,binary:binary,language:language) }.value
                guard let self else { return }; self.transcribing = false
                if text.isEmpty { self.onError?("Non ho rilevato parole. Prova a parlare più vicino al microfono.") } else { self.onTranscript?(text) }
            } catch { self?.transcribing = false; self?.onError?(error.localizedDescription) }
            try? FileManager.default.removeItem(at:url); self?.audioURL = nil
        }
    }
    func discard() {
        recorder?.stop(); recorder = nil; timer?.invalidate(); timer = nil; recording = false; level = 0
        if let url = audioURL, !transcribing { try? FileManager.default.removeItem(at:url); audioURL = nil }
    }
    nonisolated static func transcribe(_ audio: URL, binary: URL, language: String) throws -> String {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("LocalDesk-transcript-\(UUID().uuidString)")
        let textFile = output.appendingPathExtension("txt")
        defer { try? FileManager.default.removeItem(at:textFile) }
        let process = Process(); process.executableURL = binary
        process.arguments = ["-m",Paths.model.path,"-f",audio.path,"-l",language,"-t","4","-otxt","-of",output.path,"-nt","-np"]
        // Drain both output streams through one pipe while the process runs.
        let pipe = Pipe(); process.standardOutput = pipe; process.standardError = pipe
        try process.run()
        let log = pipe.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw DeskError.message("Whisper could not transcribe this recording. " + String((String(data:log,encoding:.utf8) ?? "").suffix(450))) }
        let text = try String(contentsOf:textFile,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
        return text.replacingOccurrences(of:"[BLANK_AUDIO]",with:"").trimmingCharacters(in:.whitespacesAndNewlines)
    }
    func speak(_ text: String, language: String) {
        stopSpeaking()
        let clean = text.replacingOccurrences(of:#"\[[0-9]+\]|[*#`_]"#,with:"",options:.regularExpression)
        let utterance = AVSpeechUtterance(string:clean)
        let code = language == "it" ? "it-IT" : language == "pt" ? "pt-BR" : "en-US"
        utterance.voice = AVSpeechSynthesisVoice(language:code); utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        speaking = true; synthesizer.speak(utterance)
    }
    func stopSpeaking() { synthesizer.stopSpeaking(at:.immediate); speaking = false }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { Task { @MainActor in self.speaking = false } }
}
