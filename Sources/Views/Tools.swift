import SwiftUI
import UniformTypeIdentifiers

struct IceView: View {
    @EnvironmentObject var config: ConfigManager
    var body: some View {
        Form {
            Section("雾凇拼音 · 默认输出文字") {
                Picker("默认文字", selection: $config.behavior.ice.traditional) {
                    Text("简体中文").tag(false)
                    Text("繁體中文").tag(true)
                }.disabled(config.behavior.ice.remember)
                Toggle("记忆简繁切换状态", isOn: $config.behavior.ice.remember)
                Text("开启时沿用上次切换结果。关闭后按默认文字启动。").font(.caption).foregroundStyle(.secondary)
                Toggle("允许简繁混输", isOn: $config.behavior.ice.mixed)
                Toggle("启用生僻字大字表 · 41448", isOn: $config.behavior.ice.rare)
                Toggle("保留原字与常见异体字 · 群／羣", isOn: $config.behavior.ice.variants)
                Toggle("Unicode 输入 · U62fc → 拼", isOn: $config.behavior.ice.unicode)
                Toggle("部件拆字与辅码 · uUmumu → 林", isOn: $config.behavior.ice.radical)
            }
            Section("模糊音 · 双向匹配") {
                ForEach(Ice.rules.keys.sorted(), id: \.self) { name in
                    Toggle(name, isOn: Binding(get: { config.behavior.ice.fuzzy.contains(name) }, set: {
                        if $0 { config.behavior.ice.fuzzy.insert(name) }
                        else { config.behavior.ice.fuzzy.remove(name) }
                    }))
                }
            }
            Section {
                Toggle("自动保存并部署", isOn: $config.behavior.ice.auto)
                Text("停止修改 1.5 秒后保存，写入前自动创建本地快照。关闭后请点“仅保存”，再从鼠须管菜单重新部署。").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).toggleStyle(.switch).tint(.green).navigationTitle("语言与文字")
    }
}

struct KeysView: View {
    @EnvironmentObject var config: ConfigManager
    var body: some View {
        Form {
            Section("雾凇拼音") {
                Picker("简繁切换", selection: $config.behavior.ice.shortcut) {
                    Text("仅使用原快捷键").tag("")
                    ForEach(["F","J","K","T"], id: \.self) { Text("⌃ ⇧ " + $0).tag($0) }
                }
                LabeledContent("原简繁快捷键", value: "⌃ ⇧ 4")
                LabeledContent("切换方案", value: "F4")
            }
            Section("语音识别") { ShortcutPicker() }
            Section("配置器") { LabeledContent("保存", value: "⌘ ⇧ R") }
        }.formStyle(.grouped).navigationTitle("快捷键")
    }
}

struct Phrase {
    var word: String, code: String, weight: Int
    init?(_ line: String) {
        let parts = line.components(separatedBy: "\t")
        guard !line.hasPrefix("#"), (2...3).contains(parts.count), !parts[0].isEmpty,
              !parts[1].isEmpty, !parts[1].contains(where: { $0.isWhitespace }),
              let n = Int(parts.count == 3 ? parts[2] : "1"), (0...Int(Int32.max)).contains(n) else { return nil }
        word = parts[0]; code = parts[1]; weight = n
    }
    var line: String { [word, code, String(weight)].joined(separator: "\t") }
}
struct WordsView: View {
    @EnvironmentObject var config: ConfigManager
    @LocalViewState private var query = ""
    @LocalViewState private var word = ""
    @LocalViewState private var code = ""
    @LocalViewState private var weight = "1"
    @LocalViewState private var message = ""
    @LocalViewState private var editing: Int?
    private var lines: [String] { config.behavior.phrases.components(separatedBy: "\n") }
    private func reset() { editing = nil; word = ""; code = ""; weight = "1" }
    private func merge(_ input: String) {
        var rows = lines
        var count = 0
        var lookup = [String:Int]()
        for (i,line) in rows.enumerated() {
            if let p = Phrase(line) { lookup[p.word+"\t"+p.code] = i }
        }
        for line in input.components(separatedBy: .newlines) where !line.isEmpty && !line.hasPrefix("#") {
            guard let p = Phrase(line) else { message = "第 \(count+1) 条格式无效，未写入。请用 Tab 分隔词语、编码和整数权重。"; return }
            let key = p.word+"\t"+p.code
            if let old = lookup[key], let index = editing, old != index { message = "已有相同词语和编码"; return }
            if let i = editing ?? lookup[key] { rows[i] = p.line }
            else { lookup[key] = rows.count; rows.append(p.line) }
            count += 1
        }
        if rows.last != "" { rows.append("") }
        config.behavior.phrases = rows.joined(separator: "\n")
        reset(); message = "已合并 \(count) 条"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("自定义短语 · 同词同编码更新权重，数值越大越靠前。不会修改自动学习词库。").foregroundStyle(.secondary)
            HStack {
                TextField("搜索词语或编码", text: $query)
                Button("批量导入 TXT / TSV") {
                    let panel = NSOpenPanel()
                    if panel.runModal() == .OK, let url = panel.url {
                        do { reset(); merge(try String(contentsOf: url, encoding: .utf8)) }
                        catch { message = error.localizedDescription }
                    }
                }
            }
            HStack {
                TextField("词语", text: $word)
                TextField("编码", text: $code)
                TextField("权重", text: $weight).frame(width: 70)
                Button(editing == nil ? "添加" : "更新") { merge([word,code,weight].joined(separator:"\t")) }
                    .disabled(word.isEmpty || code.isEmpty).buttonStyle(.borderedProminent)
                if editing != nil { Button("取消") { reset() } }
            }
            Text(message.isEmpty ? "导入格式为 UTF-8 文本，每行用 Tab 分隔词语、编码、可选权重。" : message).font(.caption)
            let data = lines
            List(data.indices.filter { Phrase(data[$0]) != nil && (query.isEmpty || data[$0].localizedCaseInsensitiveContains(query)) }, id: \.self) { i in
                if let p = Phrase(data[i]) {
                    HStack {
                        Text(p.word).frame(maxWidth: .infinity,alignment: .leading)
                        Text(p.code).foregroundStyle(.secondary).frame(maxWidth: .infinity,alignment: .leading)
                        Text(String(p.weight)).monospacedDigit()
                        Button("编辑") { editing = i; word = p.word; code = p.code; weight = String(p.weight) }
                        Button(role: .destructive) {
                            var rows = data; rows.remove(at: i); reset()
                            config.behavior.phrases = rows.joined(separator:"\n")
                        } label: { Image(systemName:"trash") }
                    }.buttonStyle(.borderless)
                }
            }.listStyle(.inset)
        }.padding(20).textFieldStyle(.roundedBorder).navigationTitle("个人词库")
        .onChange(of: config.behavior.phrases) { _ in reset() }
    }
}
