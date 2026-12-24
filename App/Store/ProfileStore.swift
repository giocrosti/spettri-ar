import Combine
import Foundation
import VectorARCore
import os

/// Il profilo di chi gioca, sul telefono. Si scrive a ogni cambiamento: sono pochi, e pochi byte.
@MainActor
final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()
    private static let logger = Logger(subsystem: "it.vectorar.game", category: "Profile")

    @Published private(set) var profile: PlayerProfile
    private static let file = URL.applicationSupportDirectory.appending(path: "profilo.json")

    private init() {
        let saved = try? Data(contentsOf: Self.file)
        if let saved, let read = try? JSONDecoder().decode(PlayerProfile.self, from: saved) {
            profile = read
        } else {
            // Un file illeggibile si mette da parte: il prossimo salvataggio lo cancellerebbe per sempre.
            if let saved { try? saved.write(to: Self.file.appendingPathExtension("illeggibile")) }
            profile = PlayerProfile()
        }
        #if DEBUG && targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-FreshProfile") {
            profile = PlayerProfile()
            profile.give(3_000)
        }
        if arguments.contains("-UnlockAll") { profile.unlockEverything() }
        if arguments.contains("-PaintAll") {
            for (index, kind) in WeaponKind.allCases.enumerated() { profile.use(WeaponPaint.allCases[1 + index % 8], on: kind) }
        }
        #endif
        profile.refresh(today: Self.today)
    }

    static var today: Int { DailyGoal.day(of: .now) }

    @discardableResult
    func change<T>(_ edit: (inout PlayerProfile) -> T) -> T {
        var next = profile
        next.refresh(today: Self.today)
        let result = edit(&next)
        guard next != profile else { return result }
        profile = next
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: Self.file, options: .atomic)
        } catch {
            Self.logger.error("Could not save profile: \(error.localizedDescription, privacy: .public)")
        }
        return result
    }

    #if SVILUPPO
    func reset() { change { $0 = PlayerProfile() } }
    #endif
}
