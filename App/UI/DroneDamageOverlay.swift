import SwiftUI

struct DroneDamageOverlay: View {
    let indicators: [DroneDamageIndicator]
    @ObservedObject private var preferences = GamePreferences.shared
    @ObservedObject private var tuning = TuningStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            Group {
                ForEach(indicators, id: \.id) { indicator in
                    indicatorView(indicator)
                        .position(x: geometry.size.width * CGFloat(indicator.x),
                                  y: geometry.size.height * CGFloat(indicator.y))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func indicatorView(_ indicator: DroneDamageIndicator) -> some View {
        let duration = max(0.01, Double(tuning.tuning.damageDuration))
        let progress = min(1, max(0, Double(indicator.age) / duration))
        let reduced = reduceMotion || preferences.reduceEffects
        return VStack(spacing: 3) {
            if indicator.showBar {
                GeometryReader { geometry in
                    let health = CGFloat(min(1, max(0, indicator.health)))
                    let shield = CGFloat(min(1 - Float(health), max(0, indicator.shield)))
                    let trail = CGFloat(min(1, max(0, indicator.trail)))
                    ZStack(alignment: .leading) {
                        Capsule().fill(.black.opacity(0.8))
                        if indicator.age < tuning.tuning.trailDelay * 2 {
                            Rectangle().fill(.white).frame(width: geometry.size.width * trail)
                        }
                        HStack(spacing: 0) {
                            Rectangle().fill(.red).frame(width: geometry.size.width * health)
                            Rectangle().fill(.blue).frame(width: geometry.size.width * shield)
                        }
                    }.clipShape(Capsule())
                }
                .frame(width: 76, height: 7)
            }
            if preferences.damageIndicatorsEnabled && indicator.age >= 0 && progress < 1 && (indicator.hullDamage > 0 || indicator.shieldDamage > 0) {
                HStack(spacing: 5) {
                    if indicator.shieldDamage > 0 {
                        Text("\(indicator.shieldDamage)").foregroundStyle(.cyan)
                    }
                    if indicator.hullDamage > 0 {
                        Text("\(indicator.hullDamage)").foregroundStyle(indicator.critical ? .yellow : .white)
                    }
                }
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .shadow(color: .black, radius: 2)
                .opacity(reduced ? 1 : 1 - progress)
                .offset(y: reduced ? 0 : -18 * progress)
            }
        }
    }
}
