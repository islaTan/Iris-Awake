import AppKit
import ServiceManagement
import SwiftUI

@main
struct AwakeApp: App {
    @StateObject private var power = PowerManager.shared
    @State private var autoStart: Bool

    init() {
        // 首次启动时默认注册为登录项（只做一次，之后尊重用户在菜单里的选择）。
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "didSetupLogin") {
            try? SMAppService.mainApp.register()
            defaults.set(true, forKey: "didSetupLogin")
        }
        _autoStart = State(initialValue: SMAppService.mainApp.status == .enabled)
    }

    var body: some Scene {
        MenuBarExtra {
            Text("休眠模式")
                .font(.headline)

            ForEach(PowerMode.allCases, id: \.self) { mode in
                Button {
                    power.set(mode)
                } label: {
                    Label((power.mode == mode ? "✓ " : "    ") + mode.title,
                          systemImage: mode.icon)
                }
                .disabled(power.busy)
            }

            Divider()

            Toggle("开机自动启动", isOn: Binding(
                get: { autoStart },
                set: { on in
                    do {
                        if on {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                    } catch {}
                    autoStart = SMAppService.mainApp.status == .enabled
                }
            ))

            Divider()

            Text("退出后当前模式仍然生效（重启也在）")
                .font(.caption)

            Button("恢复正常休眠并退出") {
                power.set(.sleep)
                // 给后台切换留出时间再退出。
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    NSApp.terminate(nil)
                }
            }

            Button("退出") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: power.busy ? "hourglass" : power.mode.icon)
        }
    }
}
