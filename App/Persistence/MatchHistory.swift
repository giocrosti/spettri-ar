import Foundation
import Combine
import VectorARCore

@MainActor
final class MatchHistory: ObservableObject {
    static let shared = MatchHistory()
    @Published private(set) var results: [MatchResult] = []
    private let defaults: UserDefaults
    private let storageKey = "VectorAR.matchHistory.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([MatchResult].self, from: data) {
            results = saved
        }
    }

    func record(_ result: MatchResult) {
        results.insert(result, at: 0)
        if results.count > 200 { results.removeLast(results.count - 200) }
        if let data = try? JSONEncoder().encode(results) { defaults.set(data, forKey: storageKey) }
    }

    func clear() {
        results.removeAll()
        defaults.removeObject(forKey: storageKey)
    }
}
