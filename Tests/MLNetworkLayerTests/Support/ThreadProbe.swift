import Foundation

/// Regista em que thread foi decodificado; usado para provar que a decodificação sai do actor do chamador.
struct ThreadProbe: Decodable, Sendable {
    let decodedOnMainThread: Bool

    init(from decoder: any Decoder) throws {
        decodedOnMainThread = Thread.isMainThread
    }
}
