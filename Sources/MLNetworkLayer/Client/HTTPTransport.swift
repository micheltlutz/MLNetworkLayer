public import Foundation

/// Executa um `URLRequest` e devolve os bytes e a resposta HTTP.
///
/// É o ponto de troca entre rede real e testes: em produção use ``URLSessionTransport``;
/// em testes, um tipo que devolve respostas fixas.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (data: Data, response: HTTPURLResponse)
}

/// Transporte padrão, sobre `URLSession`.
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (data: Data, response: HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, httpResponse)
    }
}
