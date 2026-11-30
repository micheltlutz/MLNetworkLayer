import Foundation
import Testing
@testable import MLNetworkLayer

/// Caminhos de erro do `NetworkManager` na API `async`.
@Suite(.tags(.networking))
struct NetworkManagerErrorTests {
    // MARK: - Status HTTP

    /// Status sem case em `HTTPErrors` não pode virar `decoderFailure` (-1001).
    @Test(arguments: [409, 422, 429, 503])
    @available(*, deprecated)
    func unmappedStatusKeepsRealHTTPCode(status: Int) async throws {
        let error = try await asyncRequestFailure(status: status)
        #expect(error.code == status)
    }

    @Test(arguments: [400, 401, 403, 404, 408, 500])
    @available(*, deprecated)
    func mappedStatusKeepsRealHTTPCode(status: Int) async throws {
        let error = try await asyncRequestFailure(status: status)
        #expect(error.code == status)
    }

    // MARK: - Corpo de erro do servidor

    /// O corpo `{message, code}` da resposta de erro tem de chegar ao app, com ou sem case mapeado.
    @Test(arguments: [404, 409])
    @available(*, deprecated)
    func serverErrorBodyReachesErrorHandler(status: Int) async throws {
        let error = try await asyncRequestFailure(
            status: status,
            body: #"{"message":"Repositório não encontrado","code":"REPO_MISSING"}"#
        )
        #expect(error.errorDescription == "Repositório não encontrado")
        #expect(error.errorCode == "REPO_MISSING")
        #expect(error.code == status)
    }

    @Test
    @available(*, deprecated)
    func errorWithoutBodyKeepsDefaultMessage() async throws {
        let error = try await asyncRequestFailure(status: 404)
        #expect(error.errorDescription == "Serviço solicitado não pode ser encontrado.")
        #expect(error.errorCode == nil)
    }

    @Test
    @available(*, deprecated)
    func errorBodyInAnotherShapeKeepsDefaultMessage() async throws {
        let error = try await asyncRequestFailure(status: 404, body: #"{"error":true,"reason":"gone"}"#)
        #expect(error.errorDescription == "Serviço solicitado não pode ser encontrado.")
        #expect(error.code == 404)
    }

    // MARK: - Decodificação

    @Test
    @available(*, deprecated)
    func invalidResponseJSONThrowsDecoderFailure() async throws {
        let error = try await asyncRequestFailure(status: 200, body: #"{"id":"não é inteiro"}"#)
        #expect(error.errorDescription == NetworkErrors.decoderFailure.errorDescription)
        #expect(error.code == nil)
    }

    // MARK: - Transporte

    @Test
    @available(*, deprecated)
    func connectionLostIsMapped() async throws {
        let error = try await asyncRequestFailure(transportError: URLError(.networkConnectionLost))
        #expect(error.errorDescription == NetworkErrors.connectionLost.errorDescription)
    }

    @Test
    @available(*, deprecated)
    func notConnectedIsMapped() async throws {
        let error = try await asyncRequestFailure(transportError: URLError(.notConnectedToInternet))
        #expect(error.errorDescription == NetworkErrors.notConnected.errorDescription)
    }

    @Test
    @available(*, deprecated)
    func otherTransportErrorIsRequestFailure() async throws {
        let error = try await asyncRequestFailure(transportError: URLError(.cannotFindHost))
        #expect(error.errorDescription == NetworkErrors.requestFailure.errorDescription)
    }

    // MARK: - Cancelamento

    /// Uma tarefa cancelada não pode chegar ao app como erro apresentável.
    @Test
    @available(*, deprecated)
    func cancelledTaskThrowsCancellationError() async throws {
        try await withMockedResponse(body: #"{"id":1,"name":"A","email":"a@example.com"}"#) { manager, config, _ in
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                let _: (MockUser, ResponseHeader?) = try await manager.request(with: config)
            }
            await #expect(throws: CancellationError.self) {
                try await task.value
            }
        }
    }

    // MARK: - Corpo da requisição

    /// `UUID` não é um valor JSON: tem de falhar com erro, sem derrubar o processo e sem enviar o pedido.
    @Test
    @available(*, deprecated)
    func invalidJSONBodyParameterThrowsWithoutSendingRequest() async throws {
        try await withMockedResponse(
            body: #"{"id":1,"name":"A","email":"a@example.com"}"#,
            configure: { config in
                config.method = .post
                config.parametersEncoding = .body
                config.parameters = ["id": UUID()]
            }
        ) { manager, config, recorder in
            await #expect(throws: ErrorHandler.self) {
                let _: (MockUser, ResponseHeader?) = try await manager.request(with: config)
            }
            #expect(recorder.requests.isEmpty)
        }
    }

    @Test
    @available(*, deprecated)
    func validJSONBodyIsSent() async throws {
        try await withMockedResponse(
            body: #"{"id":1,"name":"A","email":"a@example.com"}"#,
            configure: { config in
                config.method = .patch
                config.parametersEncoding = .body
                config.parameters = ["name": "A"]
            }
        ) { manager, config, recorder in
            let _: (MockUser, ResponseHeader?) = try await manager.request(with: config)
            let sent = try #require(recorder.requests.first)
            #expect(sent.httpMethod == "PATCH")
            #expect(sent.value(forHTTPHeaderField: "Content-Type") == "application/json")
        }
    }
}
