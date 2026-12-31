import SwiftUI

struct QuickPanel: View {
    @EnvironmentObject var config: ConfigManager
    @ObservedObject private var voice = VoiceShortcut.shared
    @Environment(\.openWindow) private var openWindow
    @LocalViewState private var message = ""
    @LocalViewState private var saving = false
    private func settings(_ tab:NavTab) {
        config.selectedTab = tab
        NSApp.keyWindow?.orderOut(nil)
        openWindow(id:"settings")
        NSApp.activate(ignoringOtherApps:true)
    }
    private func apply() {
        guard !saving else { return }
        saving = true; message = "正在部署…"
        Task {
            defer { saving = false }
            do {
                if config.hasUnsavedChanges { try config.saveConfig() }
                let result = await DeployPerformer.live.perform(config.rimeDir,.default,config.strings)
                message = result.title
            } catch { message = error.localizedDescription }
        }
    }
    private func toggle(_ value: Binding<Bool>) -> Binding<Bool> {
        Binding(get:{ value.wrappedValue },set:{ value.wrappedValue = $0; apply() })
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("鼠须管",systemImage:"character.bubble").font(.headline)
                Spacer()
                Button { settings(.ice) } label: { Image(systemName:"gearshape") }.help("打开设置")
            }
            HStack {
                Button {
                    NSApp.keyWindow?.orderOut(nil)
                    Task { try? await Task.sleep(nanoseconds:350_000_000); voice.toggle() }
                } label: {
                    Label(voice.recording ? "结束并插入" : "开始听写",systemImage:voice.recording ? "stop.fill" : "mic.fill")
                }.buttonStyle(.borderedProminent).tint(voice.recording ? .red : .accentColor)
                Spacer()
                Button(voice.key.isEmpty ? "设置快捷键" : "⌃ ⌥ " + voice.key) { settings(.voice) }
            }
            if !voice.recovered.isEmpty { Button("取回未插入的文字") { settings(.voice) } }
            Divider()
            VStack(spacing:10) {
                Toggle("简繁混输",isOn:toggle($config.behavior.ice.mixed))
                Toggle("常见异体字",isOn:toggle($config.behavior.ice.variants))
                Toggle("横排候选",isOn:toggle(Binding(get:{config.style.candidateListLayout == "linear"},set:{config.style.candidateListLayout = $0 ? "linear" : "stacked"})))
                Toggle("显示翻页按钮",isOn:toggle($config.style.showPaging))
            }.toggleStyle(.switch).disabled(saving || config.hasUnsavedChanges)
            if config.hasUnsavedChanges { Text("请先在配置器中保存或放弃未保存的修改。").font(.caption) }
            Divider()
            HStack {
                Button("个人词库") { settings(.words) }
                Spacer()
                Button("外观") { settings(.appearance) }
                Spacer()
                Button("重新部署") { apply() }.disabled(saving || config.hasUnsavedChanges)
            }
            Text(message.isEmpty ? "快捷开关立即保存并部署" : message).font(.caption).foregroundStyle(.secondary)
        }.buttonStyle(.borderless).padding(16).frame(width:280)
    }
}
