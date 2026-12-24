import SwiftUI

@main
struct VectorARApp: App {
    @UIApplicationDelegateAdaptor(OrientationPolicy.self) private var orientationPolicy
    var body: some Scene {
        WindowGroup {
            HomeScreen().task { SoulStore.shared.start() }
        }
    }
}
