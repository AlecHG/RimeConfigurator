import SwiftUI

@main
struct RimeConfiguratorApp: App {
    @StateObject private var configManager: ConfigManager
    @ObservedObject private var shortcut = VoiceShortcut.shared
    init() {
        let config = ConfigManager()
        config.loadConfig()
        _configManager = StateObject(wrappedValue: config)
    }

    var body: some Scene {
        Window("鼠须管配置器", id: "settings") {
            ContentView()
                .environmentObject(configManager)
                .frame(minWidth: 820, minHeight: 580)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 960, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) { }   // hide "New Window"
            CommandGroup(after: .appInfo) {
                Button(configManager.strings.saveAndDeployMenu) {
                    NotificationCenter.default.post(
                        name: .init("deployRime"), object: nil)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }
        MenuBarExtra("鼠须管快捷设置",systemImage:shortcut.recording ? "mic.fill" : "character.bubble") {
            QuickPanel().environmentObject(configManager)
        }.menuBarExtraStyle(.window)
    }
}

typealias LocalViewState<Value> = SwiftUI.State<Value>
