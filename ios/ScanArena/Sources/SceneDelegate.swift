import ArenaPlayKit
import ScanCaptureKit
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    // MARK: Properties

    var window: UIWindow?

    // MARK: Functions

    func scene(_ scene: UIScene, willConnectTo _: UISceneSession, options _: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else {
            return
        }
        let scan = ScanCaptureViewController()
        scan.tabBarItem = UITabBarItem(title: "Scan", image: UIImage(systemName: "viewfinder"), tag: 0)
        let play = ArenaPlayViewController()
        play.tabBarItem = UITabBarItem(title: "Play", image: UIImage(systemName: "gamecontroller"), tag: 1)
        let tabs = UITabBarController()
        tabs.viewControllers = [scan, play]

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = tabs
        window.makeKeyAndVisible()
        self.window = window
    }
}
