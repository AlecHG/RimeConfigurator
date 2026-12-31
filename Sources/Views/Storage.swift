import SwiftUI
import Yams

extension Workspace {
    func changes(from folder: URL) throws -> String {
        var output = [String]()
        let old = Workspace(dir: folder)
        for name in Self.files {
            let a = (try? old.read(name)) ?? ""
            let b = (try? read(name)) ?? ""
            if a == b { continue }
            output.append("▸ " + name)
            let original = a.components(separatedBy: "\n")
            let current = b.components(separatedBy: "\n")
            if original.count + current.count > 6000 {
                output.append("大文件已更改，行数 \(original.count) → \(current.count)")
                continue
            }
            for change in current.difference(from: original) {
                switch change {
                case let .remove(i, line, _): output.append("− \(i+1)  " + line)
                case let .insert(i, line, _): output.append("+ \(i+1)  " + line)
                }
            }
        }
        return output.isEmpty ? "与磁盘上的配置一致" : output.joined(separator:"\n")
    }
    func export(to folder: URL, platform: String, phrases: Bool, style: StyleConfig) throws -> URL {
        let dest = folder.appendingPathComponent("Rime-" + platform + "-" + UUID().uuidString.prefix(6))
        try fm.createDirectory(at: dest, withIntermediateDirectories: false)
        let out = Workspace(dir: dest)
        let files = ["default.yaml","default.custom.yaml","rime_ice.custom.yaml","rc_settings.json","lua","cn_dicts","en_dicts","opencc","symbols_caps_v.yaml","symbols_v.yaml"]
        let names = try fm.contentsOfDirectory(atPath: dir.path)
        for file in files + names.filter({ $0.hasSuffix(".dict.yaml") || $0.hasSuffix(".schema.yaml") }) {
            let source = dir.appendingPathComponent(file)
            if fm.fileExists(atPath: source.path) {
                try fm.copyItem(at: source, to: dest.appendingPathComponent(file))
            }
        }
        if phrases { try out.write(read("custom_phrase.txt"),"custom_phrase.txt") }
        if platform == "macOS" {
            for file in ["squirrel.yaml","squirrel.custom.yaml"] { try out.write(read(file), file) }
        } else if platform == "Windows" {
            let patch: Mapping = ["style/horizontal":style.candidateListLayout == "linear","style/font_face":"Microsoft YaHei","style/font_point":style.fontPoint,"style/label_font_point":style.labelFontPoint,"style/comment_font_point":style.commentFontPoint]
            try out.write(Yams.dump(object:["patch":patch]),"weasel.custom.yaml")
        }
        return dest
    }
}
struct HistoryView: View {
    @EnvironmentObject var config: ConfigManager
    @LocalViewState private var versions: [URL] = []
    @LocalViewState private var selected: URL?
    @LocalViewState private var diff = ""
    @LocalViewState private var error = ""
    @LocalViewState private var confirm = false
    private var store: Workspace { config.workspace }
    private func reload() {
        versions = ((try? store.fm.contentsOfDirectory(at: store.history, includingPropertiesForKeys: nil)) ?? [])
            .filter { store.fm.fileExists(atPath:$0.appendingPathComponent("complete").path) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        if selected == nil { selected = versions.first }
        compare()
    }
    private func compare() {
        guard let selected else { return }
        do { diff = try store.changes(from: selected) } catch { self.error = error.localizedDescription }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("每次保存前在本机备份配置、雾凇字典入口、字形脚本和自定义短语。快照含明文短语，不含学习数据库、录音或识别文本。").foregroundStyle(.secondary)
            HStack {
                Button("创建本地快照") {
                    do { selected = try store.snapshot(); reload() } catch { self.error = error.localizedDescription }
                }.disabled(config.hasUnsavedChanges)
                Button("打开备份目录") { NSWorkspace.shared.open(store.history) }.disabled(versions.isEmpty)
                Spacer()
                Button("回滚并部署") { confirm = true }.disabled(selected == nil || config.hasUnsavedChanges)
            }
            Picker("与当前配置比较",selection:$selected) {
                ForEach(versions,id:\.self) { Text($0.lastPathComponent).tag(Optional($0)) }
            }.onChange(of:selected) { _ in compare() }
            ScrollView([.vertical,.horizontal]) {
                Text(diff).font(.system(.callout,design:.monospaced)).textSelection(.enabled).padding()
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).background(.quaternary,in:RoundedRectangle(cornerRadius:10))
            Text(error).foregroundStyle(.red)
        }.padding(20).navigationTitle("版本与隐私").onAppear { reload() }
        .onChange(of:config.hasUnsavedChanges) { _ in reload() }
        .alert("用所选快照覆盖当前配置？",isPresented:$confirm) {
            Button("取消",role:.cancel) {}
            Button("回滚",role:.destructive) {
                guard let selected else { return }
                do {
                    let before = try store.snapshot()
                    do { try store.restore(selected) } catch { try store.restore(before); throw error }
                    config.loadConfig(); reload()
                    Task { config.lastDeployFeedback = await DeployPerformer.live.perform(config.rimeDir,.default,config.strings) }
                } catch { self.error = error.localizedDescription }
            }
        } message: { Text("回滚前会自动备份当前版本。") }
    }
}
struct TransferView: View {
    @EnvironmentObject var config: ConfigManager
    @LocalViewState private var platform = "macOS"
    @LocalViewState private var phrases = false
    @LocalViewState private var message = ""
    var body: some View {
        Form {
            Section("导出已保存的雾凇配置") {
                Picker("目标系统",selection:$platform) {
                    Text("macOS · 鼠须管").tag("macOS")
                    Text("Windows · 小狼毫").tag("Windows")
                    Text("Ubuntu · IBus / Fcitx 5").tag("Ubuntu")
                }
                Toggle("包含自定义短语（明文）",isOn:$phrases)
                Text("包含方案、词典、Lua 脚本与 OpenCC 数据，不含学习数据库与同步记录。仅向可信设备复制。").foregroundStyle(.secondary)
                Button("选择文件夹并导出…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true; panel.canChooseFiles = false
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    let host = platform, include = phrases, store = config.workspace, style = config.style
                    message = "正在导出…"
                    Task {
                        do {
                            let folder = try await Task.detached { try store.export(to:url,platform:host,phrases:include,style:style) }.value
                            message = folder.path; NSWorkspace.shared.open(folder)
                        } catch { message = error.localizedDescription }
                    }
                }.disabled(config.hasUnsavedChanges || message == "正在导出…")
            }
            Section("在目标机上使用") {
                Text(platform == "macOS" ? "~/Library/Rime" : platform == "Windows" ? "%APPDATA%\\Rime" : "~/.config/ibus/rime 或 ~/.local/share/fcitx5/rime").textSelection(.enabled)
                Text("先备份目标目录，确认已安装支持 Lua 的 Rime，再复制导出文件夹内的内容并重新部署。Windows 使用微软雅黑，Ubuntu 外观由桌面输入法框架管理。")
            }
            Text(message).textSelection(.enabled)
        }.formStyle(.grouped).navigationTitle("配置迁移")
    }
}
