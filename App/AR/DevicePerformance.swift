import Foundation
import VectorARCore

enum DevicePerformance {
    static var thermal: ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .serious
        }
    }

    static func tuning(for profile: GraphicsProfile) -> PerformanceTuning {
        PerformanceTuning.effective(profile: profile, thermal: thermal, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
}
