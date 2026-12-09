import Foundation

/// 三种电源模式。rawValue 顺序与原版二进制一致：0 = sleep, 1 = awake, 2 = lidAwake。
enum PowerMode: CaseIterable, Hashable {
    /// 正常行为：熄屏后系统照常休眠。
    case sleep
    /// 熄屏但不休眠：常驻 `caffeinate -ims` 的 LaunchAgent。
    case awake
    /// 合盖也不休眠：在 awake 基础上再执行 `pmset -a disablesleep 1`。
    case lidAwake

    var title: String {
        switch self {
        case .sleep: return "熄屏休眠"
        case .awake: return "熄屏不休眠"
        case .lidAwake: return "合盖不休眠"
        }
    }

    var icon: String {
        switch self {
        case .sleep: return "moon.zzz"
        case .awake: return "cup.and.saucer.fill"
        case .lidAwake: return "laptopcomputer"
        }
    }
}

final class PowerManager: ObservableObject {
    static let shared = PowerManager()

    @Published var mode: PowerMode = .sleep
    @Published var busy = false

    private static let label = "com.awake.caffeinate"
    private static let launchctl = "/bin/launchctl"
    private static let pmset = "/usr/bin/pmset"

    /// launchd 中 LaunchAgent 的服务标识，例如 `gui/501/com.awake.caffeinate`。
    private static var service: String { "gui/\(getuid())/\(label)" }

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    init() {
        refresh()
    }

    /// 在后台读取系统当前状态，再回到主线程更新界面。
    func refresh() {
        DispatchQueue.global().async {
            let mode = Self.readMode()
            DispatchQueue.main.async {
                self.mode = mode
            }
        }
    }

    /// 切换模式。正在切换或目标模式与当前相同时直接忽略。
    func set(_ target: PowerMode) {
        guard !busy, target != mode else { return }
        busy = true
        DispatchQueue.global().async {
            Self.setCaffeinate(target != .sleep)
            Self.setLidSleepDisabled(target == .lidAwake)
            let mode = Self.readMode()
            DispatchQueue.main.async {
                self.mode = mode
                self.busy = false
            }
        }
    }

    // MARK: - 读取系统状态

    /// 以系统实际状态为准，而不是 App 自己记住的状态：
    /// `pmset -g` 显示 SleepDisabled 1 → 合盖不休眠；
    /// 否则 LaunchAgent 已加载 → 熄屏不休眠；都不是 → 熄屏休眠。
    private static func readMode() -> PowerMode {
        let pm = run(pmset, ["-g"])
        if pm.output.range(of: "SleepDisabled\\s+1", options: .regularExpression) != nil {
            return .lidAwake
        }
        return run(launchctl, ["print", service]).status == 0 ? .awake : .sleep
    }

    // MARK: - caffeinate LaunchAgent

    /// 安装/卸载常驻 `caffeinate -ims` 的 LaunchAgent。
    /// RunAtLoad + KeepAlive，因此 App 退出、重启电脑后依然生效。
    private static func setCaffeinate(_ on: Bool) {
        let fm = FileManager.default
        if on {
            // 已经加载过就不用重复安装。
            if run(launchctl, ["print", service]).status == 0 { return }
            let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
              <key>Label</key><string>\(label)</string>
              <key>ProgramArguments</key>
              <array><string>/usr/bin/caffeinate</string><string>-ims</string></array>
              <key>RunAtLoad</key><true/>
              <key>KeepAlive</key><true/>
            </dict>
            </plist>
            """
            do {
                try fm.createDirectory(at: plistURL.deletingLastPathComponent(),
                                       withIntermediateDirectories: true)
                try plist.write(to: plistURL, atomically: true, encoding: .utf8)
            } catch {
                return
            }
            run(launchctl, ["bootstrap", "gui/\(getuid())", plistURL.path])
        } else {
            run(launchctl, ["bootout", service])
            try? fm.removeItem(at: plistURL)
        }
    }

    // MARK: - 合盖休眠开关

    /// 开关 `pmset -a disablesleep`。
    ///
    /// 先尝试免密 `sudo -n`；失败说明还没装 sudoers 规则，于是通过 osascript
    /// 弹一次管理员密码框：执行本次 pmset，并把只允许
    /// `pmset -a disablesleep 0/1` 的免密规则写入 /etc/sudoers.d/awake-pmset
    /// （先经 visudo 校验）。之后切换就不再需要密码。
    private static func setLidSleepDisabled(_ on: Bool) {
        let value = on ? "1" : "0"
        if run("/usr/bin/sudo", ["-n", pmset, "-a", "disablesleep", value]).status == 0 {
            return
        }
        let rule = "\(NSUserName()) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
        let command = "/usr/bin/pmset -a disablesleep \(value)"
        let script = command
            + " && f=$(mktemp) && echo '\(rule)' > $f"
            + " && /usr/sbin/visudo -cf $f >/dev/null && install -m 440 -o root -g wheel $f /etc/sudoers.d/awake-pmset;"
            + " rm -f $f"
        run("/usr/bin/osascript", ["-e", "do shell script \"\(script)\" with administrator privileges"])
    }

    // MARK: - 子进程

    /// 同步执行命令，返回退出码和 stdout（stderr 丢弃）。启动失败返回 (-1, "")。
    @discardableResult
    private static func run(_ path: String, _ args: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return (-1, "")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
