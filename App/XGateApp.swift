import SwiftUI
import UIKit

enum OrientationController {
    static var mask: UIInterfaceOrientationMask = .allButUpsideDown
}

final class XGateAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationController.mask
    }
}

@main
struct XGateApp: App {
    @UIApplicationDelegateAdaptor(XGateAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup { ContentView().preferredColorScheme(.dark) }
    }
}
