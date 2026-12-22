import ARKit
import CoreVideo
import VectorARCore
import simd

/// One bounded copy per new camera frame. No ARFrame or locked camera
/// buffers survive the update. Never feed these samples into movement.
struct DepthCoverFrame {
    let timestamp: TimeInterval
    let camera: simd_float4x4
    let inverse: simd_float4x4
    let lens: CoverDepth
    private let depths: [Float]
    private let confidence: [UInt8]
    private let row: Int
    private let confidenceRow: Int

    init?(_ frame: ARFrame) {
        guard case .normal = frame.camera.trackingState,
              let data = frame.sceneDepth ?? frame.smoothedSceneDepth,
              let scores = data.confidenceMap else { return nil }
        let map = data.depthMap
        let width = CVPixelBufferGetWidth(map), height = CVPixelBufferGetHeight(map)
        guard CVPixelBufferGetPixelFormatType(map) == kCVPixelFormatType_DepthFloat32,
              CVPixelBufferGetPixelFormatType(scores) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferGetWidth(scores) == width, CVPixelBufferGetHeight(scores) == height,
              CVPixelBufferLockBaseAddress(map, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard CVPixelBufferLockBaseAddress(scores, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(scores, .readOnly) }
        guard let d = CVPixelBufferGetBaseAddress(map),
              let c = CVPixelBufferGetBaseAddress(scores) else { return nil }
        row = CVPixelBufferGetBytesPerRow(map) / MemoryLayout<Float>.stride
        confidenceRow = CVPixelBufferGetBytesPerRow(scores)
        depths = Array(UnsafeBufferPointer(start: d.assumingMemoryBound(to: Float.self), count: row * height))
        confidence = Array(UnsafeBufferPointer(start: c.assumingMemoryBound(to: UInt8.self), count: confidenceRow * height))
        timestamp = frame.timestamp
        camera = frame.camera.transform
        inverse = camera.inverse
        let k = frame.camera.intrinsics, image = frame.camera.imageResolution
        let scale = SIMD2(Float(width) / Float(image.width), Float(height) / Float(image.height))
        lens = CoverDepth(size: [width, height], focal: SIMD2(k.columns.0.x, k.columns.1.y) * scale,
                         principal: SIMD2(k.columns.2.x, k.columns.2.y) * scale)
    }

    func read(_ x: Int, _ y: Int) -> Float? {
        guard Int(confidence[y * confidenceRow + x]) >= ARConfidenceLevel.medium.rawValue else { return nil }
        return depths[y * row + x]
    }

    func range(_ axis: SIMD3<Float>) -> Float? {
        let local = inverse * SIMD4<Float>(axis, 0)
        return lens.distance(along: SIMD3(local.x, local.y, local.z), read: read)
    }

    func hides(_ point: SIMD3<Float>, margin: Float) -> Bool {
        let local = inverse * SIMD4<Float>(point, 1)
        let ray = SIMD3(local.x, local.y, local.z)
        guard let surface = lens.distance(along: ray, read: read) else { return false }
        return surface + margin < simd_length(ray)
    }
}
