import Combine
import Foundation
import StoreKit
import VectorARCore

/// Gli acquisti di anime. Con SVILUPPO sono finti e non costano niente: senza un account Apple l'App Store
/// non risponderebbe. La strada vera si compila lo stesso, cosi' non arretra mentre il gioco va avanti.
@MainActor
final class SoulStore: ObservableObject {
    static let shared = SoulStore()

    enum Outcome: Equatable { case bought(Int), pending, cancelled, failed }

    /// Il prezzo dell'App Store nella valuta di chi compra; finche' manca vale quello di listino.
    @Published private(set) var prices: [String: String] = [:]
    @Published private(set) var busy = false
    private var products: [String: Product] = [:]
    private var updates: Task<Void, Never>?

    #if SVILUPPO
    static let simulated = true
    #else
    static let simulated = false
    #endif

    private init() {}

    /// All'avvio: un acquisto approvato mentre l'app era chiusa va accreditato adesso.
    func start() {
        guard !Self.simulated, updates == nil else { return }
        updates = Task { [weak self] in
            for await update in Transaction.unfinished { await self?.deliver(update) }
            for await update in Transaction.updates { await self?.deliver(update) }
        }
    }

    func load() async {
        guard !Self.simulated, products.isEmpty else { return }
        for product in (try? await Product.products(for: SoulPack.all.map(\.id))) ?? [] {
            products[product.id] = product
            prices[product.id] = product.displayPrice
        }
    }

    func price(_ pack: SoulPack) -> String { prices[pack.id] ?? pack.price }

    func buy(_ pack: SoulPack) async -> Outcome {
        guard !busy else { return .cancelled }
        busy = true
        defer { busy = false }
        if Self.simulated {
            ProfileStore.shared.change { _ = $0.credit(pack, receipt: "prova-\(UUID().uuidString)") }
            return .bought(pack.souls)
        }
        await load()
        guard let product = products[pack.id], let result = try? await product.purchase() else { return .failed }
        switch result {
        case .success(let verification):
            await deliver(verification)
            if case .verified = verification { return .bought(pack.souls) }
            return .failed
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: return .failed
        }
    }

    /// Prima si accredita e si scrive su disco, poi si chiude la ricevuta: al contrario, una chiusura
    /// dell'app nel mezzo farebbe perdere anime gia' pagate.
    private func deliver(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result else { return }
        if transaction.revocationDate == nil, let pack = SoulPack.named(transaction.productID) {
            ProfileStore.shared.change { _ = $0.credit(pack, receipt: String(transaction.id)) }
        }
        await transaction.finish()
    }
}
