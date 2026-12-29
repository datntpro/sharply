import Observation
import ServiceManagement
import SharplyCore

/// Opening Sharply at login. macOS owns this setting, so it is always read from there. Off unless turned on.
@MainActor
@Observable
final class LoginItem {
    private(set) var isOn = false
    private(set) var problem: String?

    func refresh() {
        let status = SMAppService.mainApp.status
        isOn = status == .enabled || status == .requiresApproval
        problem = status == .requiresApproval
            ? tr("Hãy cho phép Sharply trong Cài đặt hệ thống › Cài đặt chung › Mục đăng nhập.",
                 "Allow Sharply in System Settings › General › Login Items.") : nil
    }

    func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            refresh()
        } catch {
            refresh()
            problem = error.localizedDescription
        }
    }
}
