import UIKit

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        CrashLogger.install()
        CrashLogger.installWatchdog()
        CrashLogger.breadcrumb("launch")

        // No SceneDelegate on iOS 6 — the window is created by hand.
        let w = UIWindow(frame: UIScreen.main.bounds)
        window = w

        // Before any view controller exists: an appearance proxy only applies to views
        // created after it is set.
        Theme.applyAppearance(to: w)

        // A crash recorded by the previous run is shown before anything else, so a
        // crash-on-launch loop stays diagnosable and escapable instead of just
        // bouncing back to the home screen.
        if let report = CrashLogger.lastReport {
            w.rootViewController = CrashReportVC(
                report: report,
                onContinue: { [weak self] in
                    CrashLogger.clearCrash()
                    self?.switchTo(self?.rootForSession())
                },
                onSignOut: { [weak self] in
                    CrashLogger.clearCrash()
                    Keychain.deleteToken()
                    ResponseCache.shared.clear()
                    self?.switchTo(self?.makeLogin())
                })
        } else {
            w.rootViewController = rootForSession()
        }

        w.makeKeyAndVisible()
        return true
    }

    private func rootForSession() -> UIViewController {
        return Keychain.hasToken ? makeMainUI() : makeLogin()
    }

    private func makeLogin() -> UIViewController {
        CrashLogger.breadcrumb("makeLogin")
        let login = LoginVC()
        login.onSignedIn = { [weak self] in self?.switchTo(self?.makeMainUI()) }
        return UINavigationController(rootViewController: login)
    }

    /// Tab icons are loose PNGs, not an asset catalog: the iOS 6 runtime does not
    /// reliably read Assets.car. Both iOS 6 and 7 use only the alpha channel of a tab
    /// image, so these are plain black glyphs and the OS supplies the tint.
    private func makeMainUI() -> UIViewController {
        CrashLogger.breadcrumb("makeMainUI: start")
        let mine = RepoListVC(style: .plain)
        mine.source = .mine
        let mineNav = UINavigationController(rootViewController: mine)
        mineNav.tabBarItem = UITabBarItem(title: "Repos", image: UIImage(named: "tab-repos"), tag: 0)

        let searchNav = UINavigationController(rootViewController: SearchVC())
        searchNav.tabBarItem = UITabBarItem(title: "Search", image: UIImage(named: "tab-search"), tag: 1)

        let notifsNav = UINavigationController(rootViewController: NotificationsVC(style: .plain))
        notifsNav.tabBarItem = UITabBarItem(title: "Inbox",
                                            image: UIImage(named: "tab-notifications"), tag: 2)

        let profile = ProfileVC()
        profile.onSignedOut = { [weak self] in self?.switchTo(self?.makeLogin()) }
        let profileNav = UINavigationController(rootViewController: profile)
        profileNav.tabBarItem = UITabBarItem(title: "Profile", image: UIImage(named: "tab-profile"), tag: 3)

        let tabs = UITabBarController()
        tabs.viewControllers = [mineNav, searchNav, notifsNav, profileNav]
        CrashLogger.breadcrumb("makeMainUI: done")
        return tabs
    }

    /// Swaps the root controller. Sign-in/out must rebuild the whole tree so no screen
    /// keeps showing data belonging to the previous session.
    private func switchTo(_ vc: UIViewController?) {
        guard let vc = vc, let w = window else { return }
        UIView.transition(with: w, duration: 0.25, options: .transitionCrossDissolve,
                          animations: { w.rootViewController = vc }, completion: nil)
    }
}
