import simd

/// Dal giroscopio alla visuale. Il sensore parla negli assi del telefono (X verso
/// il lato destro, Y verso l'alto, tenuto in verticale); chi gioca ragiona negli
/// assi dello schermo, che ruotano con l'interfaccia.
public enum GyroLook: Sendable, CaseIterable {
    /// `landscapeLeft` e `landscapeRight` sono quelli di UIInterfaceOrientation:
    /// dicono da che parte sta il lato basso del telefono, non quello alto.
    case portrait, landscapeLeft, landscapeRight

    /// Alto dello schermo negli assi del telefono.
    public var up: SIMD2<Float> {
        switch self {
        case .portrait: [0, 1]
        case .landscapeLeft: [-1, 0]
        case .landscapeRight: [1, 0]
        }
    }

    /// Destra dello schermo: con `up` e lo sguardo opposto deve formare una terna destra.
    public var right: SIMD2<Float> { [up.y, -up.x] }

    /// Positivi verso sinistra e verso l'alto, come gli angoli della telecamera.
    public func turn(rate: SIMD2<Float>) -> (yaw: Float, pitch: Float) {
        (simd_dot(rate, up), simd_dot(rate, right))
    }
}
