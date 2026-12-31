import SwiftUI
typealias LocalViewState<Value> = SwiftUI.State<Value>
@main struct Smoke {
    @MainActor static func main() throws {
        let url = URL(fileURLWithPath:CommandLine.arguments[1])
        let c = ConfigManager(rimeDir:url)
        c.loadConfig()
        let w = c.workspace
        let old = c.behavior.phrases
        let schemas = c.enabledSchemas
        precondition(!old.isEmpty && schemas.first?.id == "rime_ice")
        c.behavior.ice = Ice()
        c.style.recommended()
        try c.saveConfig()
        c.loadConfig()
        precondition(c.style.fontPoint == 19 && c.style.commentFontPoint == 14 && c.enabledSchemas == schemas && old == c.behavior.phrases)
        if CommandLine.arguments.contains("--test") {
            let checkpoint = try w.snapshot()
            c.behavior.ice.fuzzy = Set(Ice.rules.keys)
            c.behavior.ice.radical = false
            c.behavior.ice.unicode = false
            c.behavior.ice.remember = false
            c.behavior.ice.traditional = true
            c.behavior.ice.rare = false
            c.behavior.phrases += "\n测试短语\tceshi\t123\n"
            try c.saveConfig()
            let changes = try w.changes(from: checkpoint)
            precondition(changes.contains("测试短语") && changes.contains("algebra"))
            for platform in ["Windows","Ubuntu","macOS"] {
                let folder = try w.export(to:url.deletingLastPathComponent(),platform:platform,phrases:false,style:c.style)
                precondition(!FileManager.default.fileExists(atPath:folder.appendingPathComponent("custom_phrase.txt").path))
                print(folder.path)
            }
            try w.restore(checkpoint)
            let restored = try w.changes(from:checkpoint)
            precondition(restored.contains("一致"))
        }
        print("OK",schemas.map(\.id),c.style.colorScheme)
    }
}
