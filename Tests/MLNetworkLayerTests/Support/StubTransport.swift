import Foundation
import MLNetworkLayer

/// Transporte de teste: responde com o que `handler` devolver e guarda os pedidos recebidos.
struct StubTransport: HTTPTransport {
    typealias Reply = (status: Int, headers: [String: String], body: String)

    let recorder = RequestRecorder()
    private let handler: @Sendable (URLRequest) async throws -> Reply

    init(handler: @escaping @Sendable (URLRequest) async throws -> Reply) {
        self.handler = handler
    }

    /// Responde sempre com o mesmo status, cabeçalhos e corpo.
    init(status: Int = 200, headers: [String: String] = [:], body: String = "") {
        self.init { _ in (status, headers, body) }
    }

    /// Responde com `replies` em ordem, uma por chamada; `nil` faz a chamada falhar com `URLError(.timedOut)`.
    init(sequence replies: [Reply?]) {
        let remaining = LockedValue(replies)
        self.init { _ in
            let next: Reply?? = remaining.withValue { $0.isEmpty ? nil : $0.removeFirst() }
            guard let reply = next else { throw URLError(.resourceUnavailable) }
            guard let reply else { throw URLError(.timedOut) }
            return reply
        }
    }

    /// Falha sempre no transporte com `error`.
    init(failingWith error: any Error) {
        self.init { _ in throw error }
    }

    func send(_ request: URLRequest) async throws -> (data: Data, response: HTTPURLResponse) {
        recorder.record(request)
        let reply = try await handler(request)
        guard
            let url = request.url,
            let response = HTTPURLResponse(
                url: url,
                statusCode: reply.status,
                httpVersion: "HTTP/1.1",
                headerFields: reply.headers
            )
        else {
            throw URLError(.badURL)
        }
        return (Data(reply.body.utf8), response)
    }
}

struct Article: Decodable, Equatable, Sendable {
    let id: Int
    let publishedAt: Date
}

struct NewArticle: Encodable, Sendable {
    let id: UUID
    let title: String
    let publishedAt: Date
}

/// Formato de erro definido pelo app, diferente do `{message, code}` da API legada.
struct APIErrorBody: Decodable, Sendable {
    let reason: String?
}

struct Unencodable: Encodable, Sendable {
    func encode(to encoder: any Encoder) throws {
        throw EncodingError.invalidValue(self, .init(codingPath: [], debugDescription: "sempre falha"))
    }
}

struct UnrelatedTransportError: Error {}

/// Valor mutável protegido por lock, para recolher o que acontece dentro de closures `@Sendable`.
final class LockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func withValue<R>(_ body: (inout Value) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }

    var current: Value { withValue { $0 } }
}
