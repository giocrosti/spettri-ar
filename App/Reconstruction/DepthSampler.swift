import ARKit
import CoreVideo
import simd

enum DepthSampler {
    /// Camera intrinsics refer to the unrotated camera image, not the SwiftUI viewport.
    static func sample(_ frame: ARFrame, step: Int, central: Bool = false, visit: (SIMD3<Float>) -> Void) {
        guard let data = frame.sceneDepth ?? frame.smoothedSceneDepth,
              let confidence = data.confidenceMap else { return }
        let depth = data.depthMap
        let width = CVPixelBufferGetWidth(depth)
        let height = CVPixelBufferGetHeight(depth)
        guard CVPixelBufferGetPixelFormatType(depth) == kCVPixelFormatType_DepthFloat32,
              CVPixelBufferGetPixelFormatType(confidence) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferGetWidth(confidence) == width,
              CVPixelBufferGetHeight(confidence) == height,
              CVPixelBufferLockBaseAddress(depth, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(depth, .readOnly) }
        guard CVPixelBufferLockBaseAddress(confidence, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(confidence, .readOnly) }
        guard let depths = CVPixelBufferGetBaseAddress(depth),
              let scores = CVPixelBufferGetBaseAddress(confidence) else { return }

        let depthStride = CVPixelBufferGetBytesPerRow(depth)
        let scoreStride = CVPixelBufferGetBytesPerRow(confidence)
        let camera = frame.camera
        let transform = camera.transform
        let k = camera.intrinsics
        let scaleX = Float(camera.imageResolution.width) / Float(width)
        let scaleY = Float(camera.imageResolution.height) / Float(height)
        let cropX = central ? width / 5 : 0
        let cropY = central ? height / 5 : 0
        for row in stride(from: cropY + step / 2, to: height - cropY, by: step) {
            let y = ((Float(row) + 0.5) * scaleY - k.columns.2.y) / k.columns.1.y
            for column in stride(from: cropX + step / 2, to: width - cropX, by: step) {
                let score = scores.load(fromByteOffset: row * scoreStride + column, as: UInt8.self)
                guard Int(score) >= ARConfidenceLevel.medium.rawValue else { continue }
                let d = depths.load(fromByteOffset: row * depthStride + column * 4, as: Float.self)
                guard d.isFinite, d >= 0.2, d <= 5 else { continue }
                let x = ((Float(column) + 0.5) * scaleX - k.columns.2.x) / k.columns.0.x
                // Depth is distance to the camera plane. ARKit looks along -Z, with +Y up.
                let world = transform * SIMD4<Float>(x * d, -y * d, -d, 1)
                visit(SIMD3(world.x, world.y, world.z))
            }
        }
    }
}
