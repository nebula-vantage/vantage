import XCTest
@testable import VantageMobile

final class OnboardingPreferenceTests: XCTestCase {
    func testExistingLibrarySkipsIntroductionOnUpgrade() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: newSuite()))
        OnboardingPreference.initialize(existingInstall: true, defaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: OnboardingPreference.completedKey))
    }

    func testNewInstallKeepsIntroductionAfterInterruptedFirstLaunch() throws {
        let suite = newSuite()
        let firstLaunch = try XCTUnwrap(UserDefaults(suiteName: suite))
        OnboardingPreference.initialize(existingInstall: false, defaults: firstLaunch)

        // Starting Games creates its library even if the user quits during the introduction.
        let nextLaunch = try XCTUnwrap(UserDefaults(suiteName: suite))
        OnboardingPreference.initialize(existingInstall: true, defaults: nextLaunch)
        let completed = try XCTUnwrap(nextLaunch.object(forKey: OnboardingPreference.completedKey) as? Bool)
        XCTAssertFalse(completed)
    }

    func testCompletedIntroductionStaysCompleted() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: newSuite()))
        defaults.set(true, forKey: OnboardingPreference.completedKey)
        OnboardingPreference.initialize(existingInstall: false, defaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: OnboardingPreference.completedKey))
    }

    private func newSuite() -> String {
        let name = "OnboardingPreferenceTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return name
    }
}
