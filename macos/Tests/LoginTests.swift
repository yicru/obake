import ServiceManagement
import Testing
@testable import obake

@MainActor
struct LoginTests {
    private final class Service: LoginService {
        enum Failure: Error { case rejected }
        var status: SMAppService.Status = .notFound
        var afterRegistration: SMAppService.Status = .enabled
        var rejectRegistration = false
        var registrations = 0
        var removals = 0

        func register() throws {
            registrations += 1
            if rejectRegistration { throw Failure.rejected }
            status = afterRegistration
        }

        func unregister() throws {
            removals += 1
            status = .notFound
        }
    }

    @Test func firstRegistrationAndRemoval() {
        let service = Service()
        let preferences = Preferences(loginService: service)
        preferences.refreshLogin()
        #expect(preferences.login == .notRegistered)
        #expect(service.registrations == 0)

        preferences.setLogin(true)
        #expect(service.registrations == 1)
        #expect(preferences.login == .enabled)
        preferences.setLogin(false)
        #expect(service.removals == 1)
        #expect(preferences.login == .notRegistered)
    }

    @Test func pendingApprovalIsReadBackAndCanBeCancelled() {
        let service = Service()
        service.afterRegistration = .requiresApproval
        let preferences = Preferences(loginService: service)
        preferences.setLogin(true)
        #expect(preferences.login == .requiresApproval)
        preferences.setLogin(true)
        #expect(service.registrations == 1)
        preferences.setLogin(false)
        #expect(service.removals == 1)
        #expect(preferences.login == .notRegistered)
    }

    @Test func failedRegistrationCanBeRetried() {
        let service = Service()
        service.rejectRegistration = true
        let preferences = Preferences(loginService: service)
        preferences.setLogin(true)
        #expect(preferences.loginError != nil)
        #expect(preferences.login == .notRegistered)

        service.rejectRegistration = false
        service.status = .notRegistered
        preferences.setLogin(true)
        #expect(service.registrations == 2)
        #expect(preferences.loginError == nil)
        #expect(preferences.login == .enabled)
    }

    @Test func updaterIsNotLoadedAtInitialization() {
        let service = Service()
        let preferences = Preferences(loginService: service)
        #expect(preferences.updatesIfLoaded == nil)
        #expect(preferences.systemShortcuts == nil)
    }
}
