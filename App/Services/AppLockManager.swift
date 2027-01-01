import Foundation
import LocalAuthentication
import Observation

/// Optional Face ID / Touch ID / device passcode app lock powered by `LocalAuthentication`.
@MainActor
@Observable
final class AppLockManager {
    static let shared = AppLockManager()

    private(set) var isLocked = false
    private(set) var isAuthenticating = false
    private(set) var lastError: String?

    init() {
        isLocked = AppSettings.appLockEnabled
    }

    func lockIfEnabled() {
        if AppSettings.appLockEnabled {
            isLocked = true
            lastError = nil
        } else {
            isLocked = false
        }
    }

    func unlock() async {
        guard AppSettings.appLockEnabled else {
            isLocked = false
            return
        }
        guard !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }

        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var authError: NSError?

        let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError)
            ? .deviceOwnerAuthentication
            : .deviceOwnerAuthenticationWithBiometrics

        guard context.canEvaluatePolicy(policy, error: &authError) else {
            lastError = authError?.localizedDescription ?? "Device authentication is unavailable."
            return
        }

        do {
            let success = try await context.evaluatePolicy(
                policy,
                localizedReason: "Unlock Finance Planner to view your spending data."
            )
            if success {
                isLocked = false
                lastError = nil
            }
        } catch {
            lastError = error.localizedDescription
        }
    }
}
