import UIKit

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        CrashLogger.install()
        CrashLogger.installWatchdog()
        CrashLogger.breadcrumb("launch")
        Demo.applyLaunchArguments()

        let w = UIWindow(frame: UIScreen.main.bounds)
        window = w

        // Before any view controller exists: an appearance proxy only applies to views
        // created after it is set.
        Theme.applyAppearance(to: w)

        // A crash recorded by the previous run is shown before anything else, so a
        // crash-on-launch loop stays diagnosable and escapable.
        if let report = CrashLogger.lastReport, !Demo.isOn {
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
        if Demo.isOn { Demo.openScreen(in: w) }
        return true
    }

    private func rootForSession() -> UIViewController {
        if Demo.isOn { return Demo.screen == "login" ? makeLogin() : makeMainUI() }
        return Keychain.hasToken ? makeMainUI() : makeLogin()
    }

    private func makeLogin() -> UIViewController {
        let login = LoginVC()
        login.onSignedIn = { [weak self] in self?.switchTo(self?.makeMainUI()) }
        return UINavigationController(rootViewController: login)
    }

    private func nav(_ root: UIViewController, _ title: String, _ icon: Icon, tag: Int) -> UINavigationController {
        let nav = UINavigationController(rootViewController: root)
        nav.navigationBar.prefersLargeTitles = true
        nav.tabBarItem = UITabBarItem(title: title, image: icon.image(25), tag: tag)
        return nav
    }

    private func makeMainUI() -> UIViewController {
        CrashLogger.breadcrumb("makeMainUI")
        let mine = RepoListVC(style: .plain)
        mine.source = .mine

        let profile = ProfileVC.make()
        profile.onSignedOut = { [weak self] in self?.switchTo(self?.makeLogin()) }

        let tabs = UITabBarController()
        tabs.viewControllers = [
            nav(mine, "Repositories", .repo, tag: 0),
            nav(SearchVC(style: .plain), "Search", .search, tag: 1),
            nav(NotificationsVC(style: .plain), "Inbox", .bell, tag: 2),
            nav(profile, "Profile", .person, tag: 3),
        ]
        prefetchInboxBadge(tabs)
        return tabs
    }

    /// The Inbox tab shows its unread count from launch, not only once it has been opened.
    /// The request is a conditional GET the Inbox makes anyway, so it usually costs a 304.
    private func prefetchInboxBadge(_ tabs: UITabBarController) {
        GitHubAPI.notifications(all: false) { [weak tabs] result in
            guard let tabs = tabs, case .success(let items) = result,
                  let item = tabs.viewControllers?[2].tabBarItem, item.badgeValue == nil else { return }
            let unread = items.filter { $0.unread }.count
            item.badgeValue = unread > 0 ? (unread > 49 ? "50+" : "\(unread)") : nil
            item.badgeColor = Theme.ui.accent
        }
    }

    /// Swaps the root controller. Sign-in/out rebuilds the whole tree so no screen keeps
    /// showing data belonging to the previous session.
    private func switchTo(_ vc: UIViewController?) {
        guard let vc = vc, let w = window else { return }
        UIView.transition(with: w, duration: 0.3, options: .transitionCrossDissolve,
                          animations: { w.rootViewController = vc }, completion: nil)
    }
}
