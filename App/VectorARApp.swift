import SwiftUI

@main
struct VectorARApp: App {
    @UIApplicationDelegateAdaptor(OrientationPolicy.self) private var orientationPolicy
    var body: some Scene {
        WindowGroup {
            GhostHomeView()
        }
    }
}
