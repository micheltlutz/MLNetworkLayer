import Foundation
import MLNetworkLayer

/// Guarda os pedidos que chegaram ao `TestMockURLProtocol` (seguro entre threads).
final class RequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URLRequest] = []

    func record(_ request: URLRequest) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(request)
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// Lançado pelos helpers quando a requisição devia falhar e teve sucesso.
struct UnexpectedSuccess: Error {}

/// Executa `operation` com um `NetworkManager` cuja sessão responde sempre com `status` e `body`,
/// ou falha no transporte com `transportError`.
@available(*, deprecated, message: "Cobre a API antiga, mantida até a 5.0.")
func withMockedResponse<R>(
    status: Int = 200,
    body: String = "",
    transportError: URLError? = nil,
    configure: (inout RequestConfig) -> Void = { _ in },
    _ operation: (NetworkManager, RequestConfig, RequestRecorder) async throws -> R
) async throws -> R {
    let token = UUID().uuidString
    let recorder = RequestRecorder()

    TestMockURLHandlerRegistry.shared.register(token: token) { request in
        recorder.record(request)
        if let transportError {
            throw transportError
        }
        guard
            let url = request.url,
            let response = HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )
        else {
            throw URLError(.badURL)
        }
        return (response, Data(body.utf8))
    }
    defer { TestMockURLHandlerRegistry.shared.unregister(token: token) }

    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [TestMockURLProtocol.self]
    let manager = NetworkManager(session: URLSession(configuration: configuration))

    var config = RequestConfig(host: "api.test", path: "/resource", debugMode: false)
    configure(&config)
    config.headers[TestMockURLProtocolConstants.mockTokenHeaderField] = token

    return try await operation(manager, config, recorder)
}

/// Faz a requisição `async` e devolve o `ErrorHandler` lançado.
@available(*, deprecated, message: "Cobre a API antiga, mantida até a 5.0.")
func asyncRequestFailure(
    status: Int = 200,
    body: String = "",
    transportError: URLError? = nil,
    configure: (inout RequestConfig) -> Void = { _ in }
) async throws -> ErrorHandler {
    try await withMockedResponse(
        status: status,
        body: body,
        transportError: transportError,
        configure: configure
    ) { manager, config, _ in
        do {
            let _: (MockUser, ResponseHeader?) = try await manager.request(with: config)
        } catch let error as ErrorHandler {
            return error
        }
        throw UnexpectedSuccess()
    }
}
