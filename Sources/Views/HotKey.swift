import SwiftUI
import Carbon

@MainActor
final class VoiceShortcut: ObservableObject {
    static let shared = VoiceShortcut()
    static let choices = ["D","V","M","Space"]
    static let keys = [kVK_ANSI_D,kVK_ANSI_V,kVK_ANSI_M,kVK_Space]
    @Published private(set) var key = ""
    @Published var error = ""
    @Published var recording = false
    private var token: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var held = false
    private var target: InsertionTarget?
    private let voice = Dictation()
    @Published var recovered = ""
    private var hud: NSPanel?
    private var dismiss: Task<Void,Never>?
    private init() {
        DispatchQueue.main.async { self.install() }
    }
    private func install() {
        var events = [kEventHotKeyPressed,kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard),eventKind: UInt32($0))
        }
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotkey = EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&hotkey) == noErr,
                  hotkey.signature == 0x52435643 else { return OSStatus(eventNotHandledErr) }
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            Task { @MainActor in VoiceShortcut.shared.handle(down) }
            return noErr
        }, 2, &events, nil, &handler)
        guard result == noErr else { error = "无法启动全局快捷键"; return }
        choose(UserDefaults.standard.string(forKey:"voiceKey") ?? "D")
    }
    func choose(_ name: String) {
        if let token { UnregisterEventHotKey(token); self.token = nil }
        key = ""; held = false; error = ""
        if let i = Self.choices.firstIndex(of:name) {
            let result = RegisterEventHotKey(UInt32(Self.keys[i]), UInt32(controlKey | optionKey),
                EventHotKeyID(signature:0x52435643,id:1), GetApplicationEventTarget(),UInt32(kEventHotKeyExclusive),&token)
            guard result == noErr else { error = "⌃⌥" + name + " 注册失败，请选择其他按键。"; return }
            key = name
        }
        UserDefaults.standard.set(key,forKey:"voiceKey")
    }
    func handle(_ down:Bool) {
        if down && !held { toggle() }
        held = down
    }
    func toggle() {
        if recording { voice.finish(); return }
        guard !Dictation.busy else { show("请先结束当前听写"); return }
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary) else {
            show("请在“隐私与安全性 → 辅助功能”允许鼠须管配置器，然后重试",seconds:6); return
        }
        guard let field = InsertionTarget.current() else { show("请将光标放入可编辑的非密码输入框"); return }
        target = field
        recording = true
        voice.text = ""
        voice.progress = { [weak self] in self?.show($0,seconds:0) }
        voice.completed = { [weak self] text, reason in
            guard let self else { return }
            self.recording = false
            defer { self.target = nil }
            guard !text.isEmpty else { self.show(reason,seconds:5); return }
            if self.target?.insert(text) == true { self.show("已插入文字",seconds:1) }
            else {
                self.recovered += text
                self.show("无法写入原输入框，文字已保留在“语音识别”页",seconds:5)
            }
        }
        Task { await voice.start() }
    }
    private func show(_ message:String,seconds:UInt64 = 3) {
        dismiss?.cancel()
        let panel = hud ?? NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        hud = panel
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isOpaque = false; panel.backgroundColor = .clear
        let view = NSHostingView(rootView: Label(message,systemImage:recording ? "waveform" : "mic")
            .font(.system(size:14,weight:.medium)).padding(.horizontal,20).padding(.vertical,12)
            .background(.regularMaterial,in:Capsule()).fixedSize())
        panel.contentView = view
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let size = view.fittingSize
        panel.setFrame(NSRect(x:screen.midX-size.width/2,y:screen.minY+65,width:size.width,height:size.height),display:true)
        panel.orderFrontRegardless()
        if seconds > 0 { dismiss = Task {
            do { try await Task.sleep(nanoseconds:seconds*1_000_000_000); panel.orderOut(nil) } catch {}
        } }
    }
}

struct InsertionTarget {
    let pid: pid_t
    let field: AXUIElement
    static func attribute(_ element:AXUIElement,_ name:String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element,name as CFString,&value) == .success else { return nil }
        return value
    }
    static func current() -> InsertionTarget? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        if let root = app.bundleURL, FileManager.default.fileExists(atPath: root.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path) {
            AXUIElementSetAttributeValue(element,"AXManualAccessibility" as CFString,kCFBooleanTrue)
        }
        guard let value = attribute(element,kAXFocusedUIElementAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let field = value as! AXUIElement
        guard attribute(field,kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
              let role = attribute(field,kAXRoleAttribute) as? String,
              [kAXTextFieldRole,kAXTextAreaRole,kAXComboBoxRole].contains(role) ||
              attribute(field,kAXSelectedTextRangeAttribute) != nil else { return nil }
        return InsertionTarget(pid:app.processIdentifier,field:field)
    }
    func insert(_ text:String) -> Bool {
        guard let now = Self.current(), pid == now.pid, CFEqual(field,now.field) else { return false }
        return AXUIElementSetAttributeValue(field,kAXSelectedTextAttribute as CFString,text as CFString) == .success
    }
}

struct ShortcutPicker: View {
    @ObservedObject var controller = VoiceShortcut.shared
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Picker("全局听写",selection:Binding(get:{controller.key},set:controller.choose)) {
                Text("关闭").tag("")
                ForEach(VoiceShortcut.choices,id:\.self) { Text("⌃ ⌥ " + $0).tag($0) }
            }.disabled(controller.recording)
            if !controller.error.isEmpty { Text(controller.error).foregroundStyle(.orange) }
            Text("光标放入输入框，按一次开始，再按一次插入。配置器需保持运行。").font(.caption).foregroundStyle(.secondary)
        }
    }
}
