import SwiftUI
import Speech
import AVFoundation

@MainActor
final class Dictation: ObservableObject {
    @Published var text = ""
    static weak var owner: Dictation?
    static var busy: Bool { owner != nil }
    var progress: ((String)->Void)?
    var completed: ((String,String)->Void)?
    private var ending = false
    @Published var status = "准备就绪" { didSet { if active { progress?(status) } } }
    @Published var active = false
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var generation = UUID()
    private var tapping = false
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    func start() async {
        guard !Self.busy else { status = "已有听写在进行"; return }
        Self.owner = self
        ending = false
        let id = UUID()
        generation = id
        active = true
        status = "正在检查权限…"
        defer { if generation == id && !tapping { stop(status) } }
        let permission = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard id == generation else { return }
        guard permission == .authorized else { status = "请在系统设置的隐私与安全性中允许语音识别。"; return }
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            status = "此设备尚不支持离线普通话识别，请在系统键盘设置下载普通话听写资源。"; return
        }
        let allowed = await AVCaptureDevice.requestAccess(for: .audio)
        guard id == generation else { return }
        guard allowed else { status = "请在系统设置中允许麦克风访问。"; return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { status = "没有可用麦克风"; return }
        let buffer = SFSpeechAudioBufferRecognitionRequest()
        buffer.requiresOnDeviceRecognition = true
        buffer.shouldReportPartialResults = true
        buffer.addsPunctuation = true
        request = buffer
        let prefix = text
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { sample, _ in buffer.append(sample) }
        tapping = true
        do { try engine.start() } catch { stop(error.localizedDescription); return }
        status = "正在本机识别…"
        task = recognizer.recognitionTask(with: buffer) { [weak self] result, error in
            Task { @MainActor in
                guard let self, self.generation == id else { return }
                if let result { self.text = prefix + result.bestTranscription.formattedString }
                if result?.isFinal == true || error != nil {
                    self.stop(error?.localizedDescription ?? "识别结束")
                }
            }
        }
    }
    func finish() {
        guard !ending else { return }
        guard tapping else { stop("听写已取消"); return }
        ending = true
        engine.stop(); engine.inputNode.removeTap(onBus:0); tapping = false
        request?.endAudio()
        status = "正在完成听写…"
        let id = generation
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if self?.generation == id { self?.stop("未识别到语音") }
        }
    }
    func stop(_ message:String = "已停止") {
        guard active else { return }
        generation = UUID()
        if tapping { engine.stop(); engine.inputNode.removeTap(onBus:0); tapping = false }
        if !ending { request?.endAudio() }
        task?.cancel(); request = nil; task = nil
        active = false; status = message
        Self.owner = nil
        let done = completed
        completed = nil; progress = nil
        done?(text,message)
        if done != nil { text = "" }
    }
}
struct VoiceView: View {
    @ObservedObject private var shortcut = VoiceShortcut.shared
    @StateObject private var voice = Dictation()
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Label("普通话 · 仅在本机识别",systemImage:"lock.shield").font(.headline)
            ShortcutPicker()
            Text("首次全局听写需允许辅助功能、麦克风和语音识别。下方按钮仅在本页听写，不保存音频。").foregroundStyle(.secondary)
            if !shortcut.recovered.isEmpty {
                HStack {
                    Text("有未插入的听写文字")
                    Button("移到编辑区") { voice.text += shortcut.recovered; shortcut.recovered = "" }.disabled(voice.active)
                    Button("丢弃") { shortcut.recovered = "" }
                }
            }
            HStack {
                Button { if voice.active { voice.finish() } else { Task { await voice.start() } } } label: {
                    Label(voice.active ? "停止识别" : "开始识别",systemImage:voice.active ? "stop.fill" : "mic.fill")
                }.buttonStyle(.borderedProminent).tint(voice.active ? .red : .accentColor)
                Text(voice.status).font(.callout)
            }
            TextEditor(text:$voice.text).font(.title3).disabled(voice.active)
            HStack {
                Button("清空") { voice.text = "" }.disabled(voice.active)
                Spacer()
                Button("复制文字") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(voice.text,forType:.string)
                }.disabled(voice.text.isEmpty)
            }
        }.padding(24).onDisappear { voice.stop() }.navigationTitle("语音识别")
    }
}
