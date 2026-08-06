import Cocoa
import ServiceManagement

/// Whether the app comes back by itself.
///
/// It did not, and nothing in the app said so. A menu-bar agent that has to be launched by
/// hand is one reboot from being uninstalled in practice: it disappears, nothing explains
/// why, and "it stopped working" is the only available reading. Every other menu-bar
/// utility on this machine — Karabiner, Clipy, RunCat — registers itself; this one was
/// simply absent from the list.
///
/// `SMAppService.mainApp` is the modern API for it (macOS 13+, which is this app's floor).
/// The older `LSSharedFileList` route is deprecated and writes into a list the user cannot
/// audit; this one appears in System Settings ▸ General ▸ Login Items under the app's own
/// name, where it can be turned off without the app's cooperation. That asymmetry is the
/// point — a thing that starts itself must be removable by the person it starts for.
enum LoginItem {
    /// Swappable so the settings window can be tested without registering anything with
    /// the system: a test that flips this switch for real would leave the runner's login
    /// items changed after it passed.
    static var service: LoginItemService = SystemLoginItem()

    static var isEnabled: Bool { service.status == .enabled }

    /// - Returns: the error, if the system refused. Reported rather than swallowed: this
    ///   can fail for reasons the user has to act on — an unsigned build, a copy running
    ///   from a quarantined folder — and a toggle that silently snaps back is worse than
    ///   one that says why.
    @discardableResult
    static func setEnabled(_ on: Bool) -> Error? {
        do {
            try on ? service.register() : service.unregister()
            debugLog("login item \(on ? "registered" : "unregistered")")
            return nil
        } catch {
            debugLog("login item \(on ? "register" : "unregister") failed: \(error)")
            return error
        }
    }
}

protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

struct SystemLoginItem: LoginItemService {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
}
