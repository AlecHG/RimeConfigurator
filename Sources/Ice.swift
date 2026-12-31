import Foundation
import Yams

typealias Mapping = [String: Any]
struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Ice: Codable, Equatable {
    var traditional = false, mixed = true, variants = true, rare = true
    var unicode = true, radical = true, remember = true, auto = true
    var shortcut = "F"
    var fuzzy = Set<String>()
    static let rules = [
        "平翘舌  z / zh · c / ch · s / sh": ["derive/^([zcs])h/$1/", "derive/^([zcs])([^h])/$1h$2/"],
        "鼻边音  n / l": ["derive/^n/l/", "derive/^l/n/"],
        "唇齿音  f / h": ["derive/^f/h/", "derive/^h/f/"],
        "前后鼻音  an / ang": ["derive/an$/ang/", "derive/ang$/an/"],
        "前后鼻音  en / eng": ["derive/en$/eng/", "derive/eng$/en/"],
        "前后鼻音  in / ing": ["derive/in$/ing/", "derive/ing$/in/"]
    ]
}

struct Workspace {
    let dir: URL
    let fm = FileManager.default
    var history: URL {
        dir.deletingLastPathComponent().appendingPathComponent("Application Support/RimeConfigurator/Snapshots")
    }
    static let files = ["squirrel.custom.yaml","default.custom.yaml","rime_ice.custom.yaml","rime_ice.dict.yaml","custom_phrase.txt","rc_settings.json","lua/rc_forms.lua"]
    func read(_ name: String) throws -> String {
        try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
    }
    func write(_ text: String, _ name: String) throws {
        let url = dir.appendingPathComponent(name)
        if (try? read(name)) == text { return }
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    func snapshot() throws -> URL {
        let folder = history.appendingPathComponent(Date().formatted(.iso8601).replacingOccurrences(of: ":", with: "-") + "-" + UUID().uuidString.prefix(5))
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            for file in Self.files where fm.fileExists(atPath: dir.appendingPathComponent(file).path) {
                try Workspace(dir: folder).write(read(file), file)
            }
            try Workspace(dir: folder).write("1","complete")
            return folder
        } catch { try? fm.removeItem(at: folder); throw error }
    }
    func restore(_ folder: URL) throws {
        let source = Workspace(dir: folder)
        guard try source.read("complete") == "1" else { throw Problem("快照不完整") }
        for file in Self.files {
            if fm.fileExists(atPath: folder.appendingPathComponent(file).path) {
                try write(source.read(file), file)
            } else if fm.fileExists(atPath: dir.appendingPathComponent(file).path) {
                try fm.removeItem(at: dir.appendingPathComponent(file))
            }
        }
    }
    func map(_ file: String) throws -> Mapping {
        guard let map = try Yams.load(yaml: read(file)) as? Mapping else { throw Problem("不能解析 " + file) }
        return map
    }
    func save(_ prefs: Ice, _ phrases: String) throws -> [String] {
        let schema = try map("rime_ice.schema.yaml")
        guard let engine = schema["engine"] as? [String:[String]],
              let switches = schema["switches"] as? [Mapping],
              let index = switches.firstIndex(where: { $0["name"] as? String == "traditionalization" }),
              let options = (try map("default.yaml")["switcher"] as? Mapping)?["save_options"] as? [String]
        else { throw Problem("雾凇方案不兼容，请检查方案和简繁开关。") }
        var patch = Mapping()
        if fm.fileExists(atPath: dir.appendingPathComponent("rime_ice.custom.yaml").path) {
            guard let existing = try map("rime_ice.custom.yaml")["patch"] as? Mapping else { throw Problem("无法合并雾凇补丁") }
            patch = existing
        }
        for key in ["filters","translators","segmentors"] {
            guard var items = engine[key] else { throw Problem("缺少 " + key) }
            if !prefs.radical { items.removeAll { $0.contains("radical_") } }
            if !prefs.unicode { items.removeAll { $0.contains("@*unicode") } }
            if key == "filters", let i = items.firstIndex(of: "simplifier@traditionalize"), prefs.mixed || prefs.variants {
                items.insert("lua_filter@*rc_forms", at: i+1)
            }
            patch["engine/" + key] = items
        }
        patch["recognizer/patterns/unicode"] = prefs.unicode ? nil : "(?!)"
        patch["recognizer/patterns/radical_lookup"] = prefs.radical ? nil : "(?!)"
        patch["switches/@\(index)/reset"] = prefs.remember ? nil : (prefs.traditional ? 1 : 0)
        patch["rc_forms/mixed"] = prefs.mixed
        patch["rc_forms/variants"] = prefs.variants
        let rules = prefs.fuzzy.sorted().flatMap { Ice.rules[$0] ?? [] }
        patch["speller/algebra/+"] = rules.isEmpty ? nil : rules
        patch["key_binder/bindings/+"] = prefs.shortcut.isEmpty ? nil :
            [prefs.shortcut, prefs.shortcut.lowercased()].map { ["when":"always","accept":"Control+Shift+" + $0,"toggle":"traditionalization"] }
        var dict = try read("rime_ice.dict.yaml")
        guard dict.contains("cn_dicts/41448"), !prefs.rare || fm.fileExists(atPath: dir.appendingPathComponent("cn_dicts/41448.dict.yaml").path) else { throw Problem("缺少雾凇 41448 大字表") }
        dict = dict.replacingOccurrences(of: #"(?m)^  (?:# *)?- cn_dicts/41448\b"#, with: prefs.rare ? "  - cn_dicts/41448" : "  # - cn_dicts/41448", options: .regularExpression)
        try write(dict,"rime_ice.dict.yaml")
        if fm.fileExists(atPath: dir.appendingPathComponent("custom_phrase.txt").path) { _ = try read("custom_phrase.txt") }
        try write(phrases,"custom_phrase.txt")
        try write(Self.lua,"lua/rc_forms.lua")
        try write(Yams.dump(object: ["patch":patch],sortKeys: true),"rime_ice.custom.yaml")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        try write(String(decoding: encoder.encode(prefs), as: UTF8.self),"rc_settings.json")
        var saved = options.filter { $0 != "traditionalization" }
        if prefs.remember { saved.append("traditionalization") }
        return saved
    }

    static let lua = """
    local M = {}
    function M.init(env)
      local cfg = env.engine.schema.config
      env.mixed = cfg:get_bool("rc_forms/mixed")
      env.variants = cfg:get_bool("rc_forms/variants")
      env.s2t = Opencc("s2t.json")
      env.t2s = Opencc("t2s.json")
    end
    local forms = {["为"]="爲",["為"]="爲",["群"]="羣",["峰"]="峯",["里"]="裏",["裡"]="裏",["台"]="臺",["秋"]="秌",["回"]="囘",["万"]="萬",["国"]="國",["体"]="體",["云"]="雲",["线"]="綫",["線"]="綫",["床"]="牀",["迹"]="跡",["叙"]="敍",["众"]="衆",["真"]="眞",["秘"]="祕",["着"]="著",["强"]="強",["才"]="纔",["册"]="冊"}
    function M.func(input, env)
      for cand in input:iter() do
        yield(cand)
        local text = cand.text
        if cand.type ~= "unicode" and text:find("[\\228-\\233]") then
          local function add(s, label)
            if s and s ~= text then yield(ShadowCandidate(cand, "rc_form", s, label)) end
          end
          if env.mixed then
            add(env.s2t:convert(text), "繁")
            add(env.t2s:convert(text), "简")
          end
          if env.variants then
            add(cand:get_genuine().text, "原")
            add(forms[text], "异")
          end
        end
      end
    end
    return M
    """
}
