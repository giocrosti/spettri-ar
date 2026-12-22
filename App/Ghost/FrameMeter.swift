import Foundation

/// Quanto e' fluida una partita e dove va il tempo: gli scatti si vedono solo sul
/// telefono, e senza numeri si tirerebbe a indovinare.
struct FrameMeter {
    private var frames = 0
    private var slow = 0
    private var slowAfterShot = 0
    private var total = 0.0
    private var sinceShot = 9.0
    private var updates = 0
    private var movement = 0.0
    private var cloth = 0.0
    private var drawing = 0.0
    private var shots = 0
    private var shooting = 0.0
    private var worstShot = 0.0

    mutating func add(frame seconds: Double) {
        frames += 1
        total += seconds
        sinceShot += seconds
        guard seconds > 1.0 / 40 else { return }
        slow += 1
        if sinceShot < 0.25 { slowAfterShot += 1 }
    }

    mutating func add(movement: Duration, cloth: Duration, drawing: Duration) {
        updates += 1
        self.movement += movement / .milliseconds(1)
        self.cloth += cloth / .milliseconds(1)
        self.drawing += drawing / .milliseconds(1)
    }

    mutating func add(shot: Duration) {
        let time = shot / .milliseconds(1)
        shots += 1
        shooting += time
        worstShot = max(worstShot, time)
        sinceShot = 0
    }

    var summary: String {
        guard frames > 0, total > 0, updates > 0 else { return "" }
        func number(_ value: Double) -> String { String(format: "%.1f", value) }
        let count = Double(updates)
        let rate = Int((Double(frames) / total).rounded())
        let afterShot = slow == 0 ? 0 : slowAfterShot * 100 / slow
        return "\(rate) fps · scatti \(slow * 100 / frames)% (\(afterShot)% dopo uno sparo) · ms: movimento "
            + "\(number(movement / count)), stoffa \(number(cloth / count)), disegno \(number(drawing / count)), "
            + "sparo \(number(shooting / Double(max(1, shots)))) max \(number(worstShot))"
    }
}
