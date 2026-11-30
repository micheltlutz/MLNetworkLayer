import Foundation

/// Marcador de resposta vazia para operações HTTP que retornam 201 sem corpo JSON.
@available(*, deprecated, message: "Use Request<Void>. Será removido na 5.0.")
public final class ResourceCreated: Decodable, Sendable {
    public init() { }
}
