import RealityKit
import SwiftUI
import UIKit
import simd

/// A separate non-AR scene for the menu. It never starts the camera session.
struct DronePreview: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(UIColor(red: 0.035, green: 0.065, blue: 0.09, alpha: 1))
        let anchor = AnchorEntity(world: SIMD3<Float>.zero)
        let drone = DroneVisual.makeScout()
        anchor.addChild(drone)

        let camera = PerspectiveCamera()
        camera.look(at: .zero, from: [0, 0.14, 0.7], relativeTo: nil)
        anchor.addChild(camera)
        let key = DirectionalLight()
        key.light.intensity = 9_000
        key.look(at: .zero, from: [-1, 1, 1], relativeTo: nil)
        anchor.addChild(key)
        let fill = DirectionalLight()
        fill.light.color = .cyan
        fill.light.intensity = 5_000
        fill.look(at: .zero, from: [1, 0.5, -0.5], relativeTo: nil)
        anchor.addChild(fill)
        view.scene.addAnchor(anchor)
        context.coordinator.start(drone)
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {}

    static func dismantleUIView(_ uiView: ARView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator {
        private var task: Task<Void, Never>?

        func start(_ drone: Entity) {
            task?.cancel()
            task = Task { [weak drone] in
                let start = ProcessInfo.processInfo.systemUptime
                while !Task.isCancelled, let drone {
                    let elapsed = Float(ProcessInfo.processInfo.systemUptime - start)
                    let preferences = GamePreferences.shared
                    let reduced = preferences.reduceEffects || UIAccessibility.isReduceMotionEnabled || DevicePerformance.tuning(for: preferences.graphicsProfile).preferredFPS == 30
                    drone.orientation = simd_quatf(angle: reduced ? 0.5 : 0.5 + sin(elapsed * 0.65) * 0.85, axis: [0, 1, 0])
                    DroneVisual.animate(drone, elapsed: elapsed, reduceEffects: reduced)
                    try? await Task.sleep(for: .milliseconds(reduced ? 100 : 32))
                }
            }
        }

        func stop() { task?.cancel(); task = nil }
    }
}
