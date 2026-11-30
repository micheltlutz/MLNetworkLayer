public import Foundation

/// O que um transporte devolve: os bytes e a resposta HTTP, antes de qualquer validação ou decodificação.
public typealias TransportResponse = (data: Data, response: HTTPURLResponse)

/// Executa um `URLRequest` e devolve os bytes e a resposta HTTP.
///
/// É o ponto de troca entre rede real e testes: em produção use ``URLSessionTransport``;
/// em testes, um tipo que devolve respostas fixas.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> TransportResponse
}

/// Transporte padrão, sobre `URLSession`.
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> TransportResponse {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, httpResponse)
    }
}
