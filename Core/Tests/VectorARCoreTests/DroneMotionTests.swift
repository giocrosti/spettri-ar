import XCTest
import VectorARCore

final class DroneMotionTests: XCTestCase {
    private typealias P = SIMD3<Float>

    func testTrackPreservesCertifiedCornerAndDoesNotExtrapolate() {
        var track = DroneMotionTrack(position: .zero)
        XCTAssertTrue(track.enqueue(to: P(1, 0, 0), duration: 0.25))
        XCTAssertEqual(track.advance(deltaTime: 0.125), P(0.5, 0, 0))
        XCTAssertTrue(track.enqueue(to: P(1, 1, 0), duration: 0.25))
        XCTAssertEqual(track.endPosition, P(1, 1, 0))
        XCTAssertEqual(track.pendingDuration, 0.375)
        XCTAssertFalse(track.canQueue)
        XCTAssertFalse(track.enqueue(to: P(2, 2, 0), duration: 0.25))
        XCTAssertEqual(track.advance(deltaTime: 0.25), P(1, 0.5, 0))
        XCTAssertTrue(track.canQueue)
        XCTAssertEqual(track.advance(deltaTime: 10), P(1, 1, 0))
        XCTAssertEqual(track.pendingDuration, 0)
        XCTAssertEqual(track.advance(deltaTime: 1), P(1, 1, 0))
    }

    func testTrackHasConstantSpeedAtDifferentFrameRates() {
        for fps in [30, 60, 120] {
            var track = DroneMotionTrack(position: .zero)
            track.enqueue(to: P(0.1, 0, 0), duration: 0.1)
            track.enqueue(to: P(0.2, 0, 0), duration: 0.1)
            for frame in 1...(fps / 5) {
                let p = track.advance(deltaTime: 1 / Float(fps))
                XCTAssertEqual(p.x, Float(frame) / Float(fps), accuracy: 1e-6)
            }
        }
    }

    func testTrackRejectsInvalidInputAndDropsBothLegsOnStop() {
        var track = DroneMotionTrack(position: .zero)
        let goal = P(1, 0, 0)
        XCTAssertFalse(track.enqueue(to: goal, duration: .nan))
        XCTAssertFalse(track.enqueue(to: goal, duration: 0))
        XCTAssertFalse(track.enqueue(to: P(.nan, 0, 0), duration: 0.1))
        XCTAssertTrue(track.enqueue(to: goal, duration: 100))
        XCTAssertEqual(track.pendingDuration, 1)
        XCTAssertTrue(track.enqueue(to: goal * 2, duration: 0.1))
        XCTAssertEqual(track.advance(deltaTime: .infinity), .zero)
        let partial = track.advance(deltaTime: 0.5)
        track.stop()
        XCTAssertEqual(track.endPosition, partial)
        XCTAssertEqual(track.advance(deltaTime: 2), partial)
        track.stop(at: .zero)
        XCTAssertEqual(track.position, .zero)
    }

    func testAcceleratesBrakesAndArrivesWithoutOvershoot() {
        var motion = DroneMotion()
        let goal = P(10, 0, 0)
        func step(_ from: P, speed: Float) -> P {
            motion.proposedPosition(from: from, towards: goal, deltaTime: 0.1,
                                    speed: speed, acceleration: 2, radius: 0.2, otherDrones: [])
        }
        let first = step(.zero, speed: 1)
        let second = step(first, speed: 1)
        let brake = step(second, speed: 0)
        let stop = step(brake, speed: 0)
        XCTAssertEqual(first.x, 0.01, accuracy: 1e-6)
        XCTAssertEqual(second.x - first.x, 0.03, accuracy: 1e-6)
        XCTAssertGreaterThan(brake.x, second.x)
        XCTAssertLessThan(stop.x - brake.x, brake.x - second.x)
        XCTAssertEqual(step(stop, speed: 0), stop)

        motion.stop()
        let nearby = P(0.1, 0, 0)
        XCTAssertEqual(motion.proposedPosition(from: .zero, towards: nearby, deltaTime: 2,
                                               speed: 1, acceleration: 1, radius: 0.2, otherDrones: []), nearby)
    }

    func testContinuesThroughWaypointsAndBrakesForReversals() {
        let waypoint = P(0.1, 0, 0)
        let straightAhead = P(1, 0, 0)
        var straight = DroneMotion()
        XCTAssertEqual(straight.proposedPosition(from: .zero, towards: waypoint, deltaTime: 1,
            speed: 1, acceleration: 2, radius: 0.2, otherDrones: [], continuingTowards: straightAhead), waypoint)
        let next = straight.proposedPosition(from: waypoint, towards: straightAhead, deltaTime: 0.1,
            speed: 1, acceleration: 2, radius: 0.2, otherDrones: [])
        XCTAssertEqual(next.x, 0.2, accuracy: 1e-6)

        var turn = DroneMotion()
        let above = P(0.1, 1, 0)
        XCTAssertEqual(turn.proposedPosition(from: .zero, towards: waypoint, deltaTime: 1,
            speed: 1, acceleration: 2, radius: 0.2, otherDrones: [], continuingTowards: above), waypoint)
        let ascent = turn.proposedPosition(from: waypoint, towards: above, deltaTime: 0.1,
            speed: 1, acceleration: 2, radius: 0.2, otherDrones: [])
        XCTAssertGreaterThan(ascent.x, waypoint.x)
        XCTAssertGreaterThan(ascent.y, waypoint.y)

        var reversal = DroneMotion()
        XCTAssertEqual(reversal.proposedPosition(from: .zero, towards: waypoint, deltaTime: 1,
            speed: 1, acceleration: 2, radius: 0.2, otherDrones: [], continuingTowards: .zero), waypoint)
        let back = reversal.proposedPosition(from: waypoint, towards: .zero, deltaTime: 0.1,
            speed: 1, acceleration: 2, radius: 0.2, otherDrones: [])
        XCTAssertEqual(back.x, 0.09, accuracy: 1e-6)
    }

    func test08TwoDronesCannotIntersectEvenWithSimultaneousConvergingMoves() {
        var left = DroneMotion()
        var right = DroneMotion()
        var p = P(-1, 0, 0)
        var q = P(1, 0, 0)
        let radius: Float = 0.25
        let crossing = left.proposedPosition(from: p, towards: P(2, 0, 0), deltaTime: 1,
                                             speed: 8, acceleration: 12, radius: radius,
                                             otherDrones: [DroneObstacle(center: q, radius: radius)])
        XCTAssertEqual(crossing, p)

        var moved = false
        for _ in 0..<20 {
            // Both proposals use the same positions, as in a simultaneous update.
            let nextP = left.proposedPosition(from: p, towards: P(2, 0, 0), deltaTime: 0.2,
                                              speed: 4, acceleration: 8, radius: radius,
                                              otherDrones: [DroneObstacle(center: q, radius: radius)])
            let nextQ = right.proposedPosition(from: q, towards: P(-2, 0, 0), deltaTime: 0.2,
                                               speed: 4, acceleration: 8, radius: radius,
                                               otherDrones: [DroneObstacle(center: p, radius: radius)])
            moved = moved || nextP != p || nextQ != q
            XCTAssertGreaterThan(nextQ.x - nextP.x, 2 * radius)
            p = nextP
            q = nextQ
        }
        XCTAssertTrue(moved)
        left.stop()
        let away = left.proposedPosition(from: p, towards: p - P(1, 0, 0), deltaTime: 0.2,
                                         speed: 1, acceleration: 2, radius: radius,
                                         otherDrones: [DroneObstacle(center: q, radius: radius)])
        XCTAssertLessThan(away.x, p.x)
    }

    func testRejectsUnsafeInitialSeparationAndInvalidObstacle() {
        var motion = DroneMotion()
        let target = P(1, 0, 0)
        for obstacle in [DroneObstacle(center: P(0.1, 0, 0), radius: 0.2),
                         DroneObstacle(center: P(.nan, 0, 0), radius: 0.2)] {
            XCTAssertEqual(motion.proposedPosition(from: .zero, towards: target, deltaTime: 0.5,
                                                   speed: 1, acceleration: 1, radius: 0.2,
                                                   otherDrones: [obstacle]), .zero)
        }
        XCTAssertEqual(motion.proposedPosition(from: .zero, towards: target, deltaTime: 0.5,
                                               speed: -1, acceleration: 1, radius: 0.2, otherDrones: []), .zero)
    }
}
