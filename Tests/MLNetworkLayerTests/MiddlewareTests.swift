import Foundation
import Testing
import MLNetworkLayer

private func makeClient(_ transport: StubTransport, middlewares: [any Middleware]) throws -> APIClient {
    APIClient(
        baseURL: try #require(URL(string: "https://api.test/v1")),
        transport: transport,
        middlewares: middlewares
    )
}

private func sendFailure<T: Decodable & Sendable>(_ client: APIClient, _ request: Request<T>) async -> NetworkError? {
    do {
        _ = try await client.send(request)
        return nil
    } catch {
        return error
    }
}

private let userJSON = #"{"id":1,"name":"Ana","email":"ana@example.com"}"#
private let ok: StubTransport.Reply = (200, [:], userJSON)
private let unavailable: StubTransport.Reply = (503, [:], "")

/// Acrescenta um cabeçalho, como faria um middleware de autenticação.
private struct HeaderMiddleware: Middleware {
    let field: String
    let value: String

    func intercept(
        _ request: URLRequest,
        next: any HTTPTransport
    ) async throws -> TransportResponse {
        var request = request
        request.setValue(value, forHTTPHeaderField: field)
        return try await next.send(request)
    }
}

/// Regista a ordem em que a cadeia entra e sai de cada middleware.
private struct TraceMiddleware: Middleware {
    let name: String
    let trace: LockedValue<[String]>

    func intercept(
        _ request: URLRequest,
        next: any HTTPTransport
    ) async throws -> TransportResponse {
        trace.withValue { $0.append("\(name) antes") }
        let response = try await next.send(request)
        trace.withValue { $0.append("\(name) depois") }
        return response
    }
}

/// Responde sem chamar o resto da cadeia, como faria um cache.
private struct CannedMiddleware: Middleware {
    let body: String

    func intercept(
        _ request: URLRequest,
        next: any HTTPTransport
    ) async throws -> TransportResponse {
        guard
            let url = request.url,
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)
        else { throw URLError(.badURL) }
        return (Data(body.utf8), response)
    }
}

private struct FailingMiddleware: Middleware {
    let error: any Error

    func intercept(
        _ request: URLRequest,
        next: any HTTPTransport
    ) async throws -> TransportResponse {
        throw error
    }
}

// MARK: - Cadeia

@Suite(.tags(.networking))
struct MiddlewareChainTests {
    /// Autenticação entra por middleware, sem tocar nas rotas.
    @Test
    func middlewareCanAddHeadersToEveryRequest() async throws {
        let transport = StubTransport(body: userJSON)
        let client = try makeClient(transport, middlewares: [HeaderMiddleware(field: "Authorization", value: "Bearer abc")])

        _ = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(transport.recorder.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer abc")
    }

    @Test
    func firstMiddlewareIsOutermost() async throws {
        let trace = LockedValue<[String]>([])
        let client = try makeClient(
            StubTransport(body: userJSON),
            middlewares: [TraceMiddleware(name: "A", trace: trace), TraceMiddleware(name: "B", trace: trace)]
        )

        _ = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(trace.current == ["A antes", "B antes", "B depois", "A depois"])
    }

    @Test
    func middlewareCanAnswerWithoutReachingTheTransport() async throws {
        let transport = StubTransport(status: 500)
        let client = try makeClient(transport, middlewares: [CannedMiddleware(body: userJSON)])

        let user = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(user == MockUser(id: 1, name: "Ana", email: "ana@example.com"))
        #expect(transport.recorder.requests.isEmpty)
    }

    @Test
    func errorThrownByMiddlewareBecomesNetworkError() async throws {
        let client = try makeClient(StubTransport(), middlewares: [FailingMiddleware(error: URLError(.userAuthenticationRequired))])

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .transport(let urlError) = error else {
            Issue.record("esperava .transport, veio \(String(describing: error))")
            return
        }
        #expect(urlError.code == .userAuthenticationRequired)
    }
}

// MARK: - Retry

@Suite(.tags(.networking))
struct RetryMiddlewareTests {
    /// Retry cujas esperas ficam registadas em vez de acontecerem.
    private func recordingRetry(maxAttempts: Int = 3, delays: LockedValue<[TimeInterval]>) -> RetryMiddleware {
        RetryMiddleware(maxAttempts: maxAttempts, baseDelay: 0.5) { delay in
            delays.withValue { $0.append(delay) }
        }
    }

    @Test
    func retriesRetryableStatusWithExponentialBackoffUntilSuccess() async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(sequence: [unavailable, unavailable, ok])
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        let user = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(user.name == "Ana")
        #expect(transport.recorder.requests.count == 3)
        #expect(delays.current == [0.5, 1.0])
    }

    @Test
    func givesUpAfterMaxAttemptsWithTheLastResponse() async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(sequence: [unavailable, unavailable, unavailable, ok])
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        #expect(error?.statusCode == 503)
        #expect(transport.recorder.requests.count == 3)
        #expect(delays.current == [0.5, 1.0])
    }

    @Test
    func givesUpAfterMaxAttemptsWithTheLastTransportError() async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(sequence: [nil, nil, nil, ok])
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .transport(let urlError) = error else {
            Issue.record("esperava .transport, veio \(String(describing: error))")
            return
        }
        #expect(urlError.code == .timedOut)
        #expect(transport.recorder.requests.count == 3)
    }

    @Test
    func retriesTransientTransportErrors() async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(sequence: [nil, ok])
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        let user = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(user.name == "Ana")
        #expect(transport.recorder.requests.count == 2)
    }

    @Test(arguments: [408, 429, 500, 502, 503, 504])
    func retriesEachTransientStatus(status: Int) async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(sequence: [(status, [:], ""), ok])
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        _ = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(transport.recorder.requests.count == 2)
    }

    @Test(arguments: [
        URLError.Code.timedOut, .networkConnectionLost, .notConnectedToInternet,
        .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed
    ])
    func retriesEachTransientTransportError(code: URLError.Code) async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let calls = LockedValue(0)
        let transport = StubTransport { _ in
            let call = calls.withValue { value -> Int in
                value += 1
                return value
            }
            if call == 1 { throw URLError(code) }
            return ok
        }
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        _ = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(transport.recorder.requests.count == 2)
    }

    /// Erros que não se resolvem repetindo (URL inválida, certificado) não são repetidos.
    @Test(arguments: [URLError.Code.badURL, .serverCertificateUntrusted, .userAuthenticationRequired])
    func doesNotRetryPermanentTransportErrors(code: URLError.Code) async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(failingWith: URLError(code))
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .transport(let urlError) = error else {
            Issue.record("esperava .transport, veio \(String(describing: error))")
            return
        }
        #expect(urlError.code == code)
        #expect(transport.recorder.requests.count == 1)
    }

    @Test(arguments: [HTTPMethod.get, .put, .delete, .head, .options])
    func retriesIdempotentMethods(method: HTTPMethod) async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(sequence: [unavailable, (204, [:], "")])
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        try await client.send(Request<Void>(method, "/users/1"))

        #expect(transport.recorder.requests.count == 2)
    }

    /// Repetir um POST pode duplicar o efeito no servidor.
    @Test(arguments: [HTTPMethod.post, .patch])
    func doesNotRetryNonIdempotentMethods(method: HTTPMethod) async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(sequence: [unavailable, ok])
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        let error = await sendFailure(client, Request<MockUser>(method, "/users"))

        #expect(error?.statusCode == 503)
        #expect(transport.recorder.requests.count == 1)
    }

    @Test(arguments: [400, 401, 404, 409])
    func doesNotRetryClientErrors(status: Int) async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(sequence: [(status, [:], ""), ok])
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        #expect(error?.statusCode == status)
        #expect(transport.recorder.requests.count == 1)
    }

    @Test
    func doesNotRetryCancellation() async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(failingWith: URLError(.cancelled))
        let client = try makeClient(transport, middlewares: [recordingRetry(delays: delays)])

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .cancelled = error else {
            Issue.record("esperava .cancelled, veio \(String(describing: error))")
            return
        }
        #expect(transport.recorder.requests.count == 1)
    }

    /// Cancelar durante a espera interrompe as tentativas.
    @Test
    func cancellationDuringBackoffStopsRetrying() async throws {
        let transport = StubTransport(sequence: [unavailable, ok])
        let retry = RetryMiddleware(maxAttempts: 3, baseDelay: 0.5) { _ in throw CancellationError() }
        let client = try makeClient(transport, middlewares: [retry])

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .cancelled = error else {
            Issue.record("esperava .cancelled, veio \(String(describing: error))")
            return
        }
        #expect(transport.recorder.requests.count == 1)
    }

    /// Sem teto, a espera exponencial chega a minutos em poucas tentativas.
    @Test
    func backoffIsCappedAtMaxDelay() async throws {
        let delays = LockedValue<[TimeInterval]>([])
        let transport = StubTransport(sequence: [unavailable, unavailable, unavailable, unavailable, ok])
        let retry = RetryMiddleware(maxAttempts: 5, baseDelay: 1, maxDelay: 3) { delay in
            delays.withValue { $0.append(delay) }
        }
        let client = try makeClient(transport, middlewares: [retry])

        _ = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(delays.current == [1, 2, 3, 3])
    }

    /// Configuração inválida não pode derrubar o processo na hora de esperar.
    @Test(arguments: [-1.0, -.infinity, .nan])
    func invalidBaseDelayIsTreatedAsNoDelay(baseDelay: TimeInterval) async throws {
        let transport = StubTransport(sequence: [unavailable, ok])
        let client = try makeClient(transport, middlewares: [RetryMiddleware(maxAttempts: 2, baseDelay: baseDelay)])

        let user = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(user.name == "Ana")
        #expect(transport.recorder.requests.count == 2)
    }

    /// A espera padrão é real: com atraso mínimo, a segunda tentativa acontece.
    @Test
    func defaultSleepWaitsAndRetries() async throws {
        let transport = StubTransport(sequence: [unavailable, ok])
        let client = try makeClient(transport, middlewares: [RetryMiddleware(maxAttempts: 2, baseDelay: 0.001)])

        let user = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(user.name == "Ana")
        #expect(transport.recorder.requests.count == 2)
    }
}

// MARK: - Log

@Suite(.tags(.networking))
struct LoggingMiddlewareTests {
    @Test
    func logsMethodURLStatusAndSize() async throws {
        let messages = LockedValue<[String]>([])
        let logging = LoggingMiddleware { message in messages.withValue { $0.append(message) } }
        let client = try makeClient(StubTransport(body: userJSON), middlewares: [logging])

        _ = try await client.send(Request<MockUser>.get("/users/1"))

        let message = try #require(messages.current.first)
        #expect(messages.current.count == 1)
        #expect(message.hasPrefix("GET https://api.test/v1/users/1 → 200 in "))
        #expect(message.hasSuffix(" ms, 47 bytes"))
    }

    @Test
    func logsTransportFailureAndRethrows() async throws {
        let messages = LockedValue<[String]>([])
        let logging = LoggingMiddleware { message in messages.withValue { $0.append(message) } }
        let client = try makeClient(StubTransport(failingWith: URLError(.timedOut)), middlewares: [logging])

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .transport(let urlError) = error else {
            Issue.record("esperava .transport, veio \(String(describing: error))")
            return
        }
        #expect(urlError.code == .timedOut)
        let message = try #require(messages.current.first)
        #expect(message.hasPrefix("GET https://api.test/v1/users/1 → failed in "))
    }

    /// O construtor com `os.Logger` não pode alterar a resposta que atravessa a cadeia.
    @Test
    func osLoggerVariantPassesTheResponseThrough() async throws {
        let client = try makeClient(StubTransport(body: userJSON), middlewares: [LoggingMiddleware()])

        let user = try await client.send(Request<MockUser>.get("/users/1"))

        #expect(user == MockUser(id: 1, name: "Ana", email: "ana@example.com"))
    }

    @Test
    func headersAreNotLoggedByDefault() async throws {
        let messages = LockedValue<[String]>([])
        let logging = LoggingMiddleware { message in messages.withValue { $0.append(message) } }
        let client = try makeClient(
            StubTransport(body: userJSON),
            middlewares: [HeaderMiddleware(field: "X-Trace", value: "abc"), logging]
        )

        _ = try await client.send(Request<MockUser>.get("/users/1"))

        let message = try #require(messages.current.first)
        #expect(message.contains("X-Trace") == false)
    }

    /// Com cabeçalhos ligados, credenciais não podem aparecer no log.
    @Test(arguments: ["Authorization", "authorization", "Cookie", "Proxy-Authorization", "X-API-Key"])
    func sensitiveHeadersAreRedacted(field: String) async throws {
        let messages = LockedValue<[String]>([])
        let logging = LoggingMiddleware(includeHeaders: true) { message in messages.withValue { $0.append(message) } }
        let client = try makeClient(
            StubTransport(body: userJSON),
            middlewares: [
                HeaderMiddleware(field: field, value: "segredo-123"),
                HeaderMiddleware(field: "X-Trace", value: "abc"),
                logging
            ]
        )

        _ = try await client.send(Request<MockUser>.get("/users/1"))

        let message = try #require(messages.current.first)
        #expect(message.contains("segredo-123") == false)
        #expect(message.contains("<redacted>"))
        #expect(message.contains("X-Trace: abc"))
    }
}
