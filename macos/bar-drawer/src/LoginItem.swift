// 登录时自动启动。用系统的登录项，用户在「系统设置 → 通用 → 登录项」里也能看到和关掉。
import ServiceManagement

enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    /// 返回设置后的真实状态。被用户在系统设置里关掉时，这里打不开，需要请用户自己去打开。
    @discardableResult static func set(_ on: Bool) -> Bool {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
        return isOn
    }
}
