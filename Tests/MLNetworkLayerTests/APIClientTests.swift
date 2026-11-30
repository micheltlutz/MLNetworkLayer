import Foundation
import Testing
import MLNetworkLayer

private func makeClient(
    _ transport: StubTransport,
    baseURL: String = "https://api.test/v1",
    defaultHeaders: [String: String] = [:]
) throws -> APIClient {
    APIClient(
        baseURL: try #require(URL(string: baseURL)),
        transport: transport,
        defaultHeaders: defaultHeaders,
        decoder: {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return decoder
        },
        encoder: {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            return encoder
        }
    )
}

/// Devolve o `NetworkError` lançado ao enviar `request`, ou `nil` se teve sucesso.
private func sendFailure<T: Decodable & Sendable>(_ client: APIClient, _ request: Request<T>) async -> NetworkError? {
    do {
        _ = try await client.send(request)
        return nil
    } catch {
        return error
    }
}

private func sendFailure(_ client: APIClient, _ request: Request<Void>) async -> NetworkError? {
    do {
        try await client.send(request)
        return nil
    } catch {
        return error
    }
}

private let userJSON = #"{"id":1,"name":"Ana","email":"ana@example.com"}"#

// MARK: - Montagem da requisição

@Suite(.tags(.networking))
struct APIClientRequestTests {
    @Test(arguments: [
        ("https://api.test", "/users", "https://api.test/users"),
        ("https://api.test/v1", "/users", "https://api.test/v1/users"),
        ("https://api.test/v1/", "/users", "https://api.test/v1/users"),
        ("https://api.test/v1", "users", "https://api.test/v1/users"),
        ("http://localhost:8080", "/health", "http://localhost:8080/health")
    ])
    func joinsBaseURLAndPath(baseURL: String, path: String, expected: String) async throws {
        let transport = StubTransport()
        let client = try makeClient(transport, baseURL: baseURL)

        try await client.send(Request<Void>.get(path))

        #expect(transport.recorder.requests.first?.url?.absoluteString == expected)
    }

    @Test
    func sendsQueryItems() async throws {
        let transport = StubTransport()
        let client = try makeClient(transport)

        try await client.send(
            Request<Void>.get("/search", query: [
                URLQueryItem(name: "q", value: "swift"),
                URLQueryItem(name: "page", value: "2")
            ])
        )

        #expect(transport.recorder.requests.first?.url?.absoluteString == "https://api.test/v1/search?q=swift&page=2")
    }

    /// `URLComponents` deixa `+` passar, e o servidor lê `+` como espaço.
    @Test
    func percentEncodesPlusInQueryValues() async throws {
        let transport = StubTransport()
        let client = try makeClient(transport)

        try await client.send(
            Request<Void>.get("/events", query: [URLQueryItem(name: "since", value: "2026-11-30T10:00:00+00:00")])
        )

        #expect(
            transport.recorder.requests.first?.url?.absoluteString
                == "https://api.test/v1/events?since=2026-11-30T10:00:00%2B00:00"
        )
    }

    @Test
    func sendsEachHTTPMethodFactory() async throws {
        let transport = StubTransport()
        let client = try makeClient(transport)

        try await client.send(Request<Void>.get("/r"))
        try await client.send(Request<Void>.post("/r"))
        try await client.send(Request<Void>.put("/r"))
        try await client.send(Request<Void>.patch("/r"))
        try await client.send(Request<Void>.delete("/r"))

        #expect(transport.recorder.requests.map(\.httpMethod) == ["GET", "POST", "PUT", "PATCH", "DELETE"])
    }

    /// O método tem de sair exatamente como no HTTP, incluindo os que o Foundation não normaliza
    /// (`PATCH` e `TRACE` saíam em minúsculas na 3.0.0).
    @Test(arguments: [
        (HTTPMethod.get, "GET"),
        (HTTPMethod.post, "POST"),
        (HTTPMethod.put, "PUT"),
        (HTTPMethod.patch, "PATCH"),
        (HTTPMethod.delete, "DELETE"),
        (HTTPMethod.head, "HEAD"),
        (HTTPMethod.options, "OPTIONS"),
        (HTTPMethod.connect, "CONNECT"),
        (HTTPMethod.trace, "TRACE")
    ])
    func sendsExactHTTPMethodOnTheWire(method: HTTPMethod, expected: String) async throws {
        let transport = StubTransport()
        let client = try makeClient(transport)

        try await client.send(Request<Void>(method, "/resource"))

        #expect(transport.recorder.requests.first?.httpMethod == expected)
    }

    @Test
    func encodesBodyWithClientEncoder() async throws {
        let transport = StubTransport(body: #"{"id":7,"publishedAt":"2026-11-30T10:00:00Z"}"#)
        let client = try makeClient(transport)
        let payload = NewArticle(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001")),
            title: "Olá",
            publishedAt: Date(timeIntervalSince1970: 0)
        )

        _ = try await client.send(Request<Article>.post("/articles", body: payload))

        let sent = try #require(transport.recorder.requests.first)
        let body = try #require(sent.httpBody.flatMap { String(data: $0, encoding: .utf8) })
        #expect(body == #"{"id":"00000000-0000-0000-0000-000000000001","publishedAt":"1970-01-01T00:00:00Z","title":"Olá"}"#)
        #expect(sent.value(forHTTPHeaderField: "Content-Type") == "application/json")
    }

    @Test
    func requestWithoutBodyHasNoContentType() async throws {
        let transport = StubTransport()
        let client = try makeClient(transport)

        try await client.send(Request<Void>.get("/users"))

        let sent = try #require(transport.recorder.requests.first)
        #expect(sent.value(forHTTPHeaderField: "Content-Type") == nil)
        #expect(sent.httpBody == nil)
        #expect(sent.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test
    func requestHeadersOverrideDefaultHeaders() async throws {
        let transport = StubTransport()
        let client = try makeClient(transport, defaultHeaders: ["X-Client": "app", "X-Trace": "default"])
        var request = Request<Void>.get("/users")
        request.headers = ["X-Trace": "request"]

        try await client.send(request)

        let sent = try #require(transport.recorder.requests.first)
        #expect(sent.value(forHTTPHeaderField: "X-Client") == "app")
        #expect(sent.value(forHTTPHeaderField: "X-Trace") == "request")
    }

    /// Nomes de cabeçalho não diferenciam maiúsculas: o da requisição vence mesmo escrito de outra forma.
    @Test
    func requestHeadersOverrideDefaultHeadersIgnoringCase() async throws {
        let transport = StubTransport()
        let client = try makeClient(transport, defaultHeaders: ["Authorization": "Bearer padrão", "Accept": "text/plain"])
        var request = Request<Void>.get("/users")
        request.headers = ["authorization": "Bearer da rota"]

        try await client.send(request)

        let sent = try #require(transport.recorder.requests.first)
        #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer da rota")
        #expect(sent.value(forHTTPHeaderField: "Accept") == "text/plain")
    }
}

// MARK: - Resposta

@Suite(.tags(.networking))
struct APIClientResponseTests {
    @Test
    func decodesResponseWithClientDecoder() async throws {
        let transport = StubTransport(body: #"{"id":7,"publishedAt":"2026-11-30T10:00:00Z"}"#)
        let client = try makeClient(transport)

        let article = try await client.send(Request<Article>.get("/articles/7"))

        #expect(article == Article(id: 7, publishedAt: Date(timeIntervalSince1970: 1_796_032_800)))
    }

    /// 204 sem corpo é sucesso para `Request<Void>`; não existe mais a troca de corpo vazio por `{}`.
    @Test
    func voidRequestAcceptsEmptyBody() async throws {
        let transport = StubTransport(status: 204)
        let client = try makeClient(transport)

        try await client.send(Request<Void>.delete("/users/1"))

        #expect(transport.recorder.requests.count == 1)
    }

    @Test
    func responseExposesStatusAndHeaders() async throws {
        let transport = StubTransport(status: 201, headers: ["Location": "/users/1"], body: userJSON)
        let client = try makeClient(transport)

        let response = try await client.response(for: Request<MockUser>.post("/users"))

        #expect(response.value == MockUser(id: 1, name: "Ana", email: "ana@example.com"))
        #expect(response.statusCode == 201)
        #expect(response.header("location") == "/users/1")
    }

    /// Um 201 sem corpo: status e cabeçalhos têm de chegar a quem chama.
    @Test
    func responseForVoidRequestExposesStatusAndHeaders() async throws {
        let transport = StubTransport(status: 201, headers: ["Location": "/users/7"])
        let client = try makeClient(transport)

        let response = try await client.response(for: Request<Void>.post("/users"))

        #expect(response.statusCode == 201)
        #expect(response.header("location") == "/users/7")
        #expect(transport.recorder.requests.first?.httpMethod == "POST")
    }

    /// Como em `send`, o corpo de uma rota `Request<Void>` é ignorado, não decodificado.
    @Test
    func responseForVoidRequestIgnoresTheBody() async throws {
        let client = try makeClient(StubTransport(status: 200, body: "isto não é JSON"))

        let response = try await client.response(for: Request<Void>.put("/users/7"))

        #expect(response.statusCode == 200)
    }

    @Test
    func responseForVoidRequestThrowsOnNon2xx() async throws {
        let client = try makeClient(StubTransport(status: 404))

        do {
            _ = try await client.response(for: Request<Void>.delete("/users/7"))
            Issue.record("esperava NetworkError.http")
        } catch {
            #expect(error.statusCode == 404)
        }
    }
}

// MARK: - Erros

@Suite(.tags(.networking))
struct APIClientErrorTests {
    @Test(arguments: [400, 409, 503])
    func non2xxThrowsHTTPFailureWithStatusAndBody(status: Int) async throws {
        let transport = StubTransport(
            status: status,
            headers: ["Retry-After": "30"],
            body: #"{"error":true,"reason":"Categoria em uso"}"#
        )
        let client = try makeClient(transport)

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .http(let failure) = error else {
            Issue.record("esperava .http, veio \(String(describing: error))")
            return
        }
        #expect(failure.statusCode == status)
        #expect(failure.decode(APIErrorBody.self)?.reason == "Categoria em uso")
        #expect(failure.header("retry-after") == "30")
    }

    @Test
    func non2xxAlsoFailsVoidRequests() async throws {
        let client = try makeClient(StubTransport(status: 404))

        let error = await sendFailure(client, Request<Void>.delete("/users/1"))

        #expect(error?.statusCode == 404)
    }

    @Test
    func invalidJSONThrowsDecodingWithOriginalBody() async throws {
        let client = try makeClient(StubTransport(body: #"{"id":"não é inteiro"}"#))

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .decoding(let decodingError, let body) = error else {
            Issue.record("esperava .decoding, veio \(String(describing: error))")
            return
        }
        #expect(String(data: body, encoding: .utf8) == #"{"id":"não é inteiro"}"#)
        guard case .typeMismatch(_, let context) = decodingError else {
            Issue.record("esperava typeMismatch, veio \(decodingError)")
            return
        }
        #expect(context.codingPath.map(\.stringValue) == ["id"])
    }

    @Test
    func emptyBodyForDecodableResponseThrowsDecoding() async throws {
        let client = try makeClient(StubTransport(status: 204))

        let error = await sendFailure(client, Request<[MockUser]>.get("/users"))

        guard case .decoding = error else {
            Issue.record("esperava .decoding, veio \(String(describing: error))")
            return
        }
    }

    @Test
    func transportURLErrorIsPreserved() async throws {
        let client = try makeClient(StubTransport(failingWith: URLError(.notConnectedToInternet)))

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .transport(let urlError) = error else {
            Issue.record("esperava .transport, veio \(String(describing: error))")
            return
        }
        #expect(urlError.code == .notConnectedToInternet)
    }

    @Test
    func otherTransportErrorIsUnknown() async throws {
        let client = try makeClient(StubTransport(failingWith: UnrelatedTransportError()))

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .unknown(let underlying) = error else {
            Issue.record("esperava .unknown, veio \(String(describing: error))")
            return
        }
        #expect(underlying is UnrelatedTransportError)
    }

    @Test
    func unencodableBodyThrowsEncodingWithoutSending() async throws {
        let transport = StubTransport()
        let client = try makeClient(transport)

        let error = await sendFailure(client, Request<Void>.post("/users", body: Unencodable()))

        guard case .encoding = error else {
            Issue.record("esperava .encoding, veio \(String(describing: error))")
            return
        }
        #expect(transport.recorder.requests.isEmpty)
    }

    /// Base sem esquema ou host (por exemplo "api.test/v1") tem de falhar com erro claro, antes da rede.
    @Test(arguments: ["api.test/v1", "/v1", "https://"])
    func baseURLWithoutSchemeOrHostThrowsInvalidURLWithoutSending(baseURL: String) async throws {
        let transport = StubTransport()
        let client = try makeClient(transport, baseURL: baseURL)

        let error = await sendFailure(client, Request<Void>.get("/users"))

        guard case .invalidURL(_, let path) = error else {
            Issue.record("esperava .invalidURL, veio \(String(describing: error))")
            return
        }
        #expect(path == "/users")
        #expect(transport.recorder.requests.isEmpty)
    }

    /// Tarefa já cancelada: `.cancelled`, e nada sai para a rede.
    @Test
    func cancelledTaskThrowsCancelledWithoutSending() async throws {
        let transport = StubTransport(body: userJSON)
        let client = try makeClient(transport)

        let task = Task { () -> NetworkError? in
            withUnsafeCurrentTask { $0?.cancel() }
            return await sendFailure(client, Request<MockUser>.get("/users/1"))
        }

        let error = await task.value
        guard case .cancelled = error else {
            Issue.record("esperava .cancelled, veio \(String(describing: error))")
            return
        }
        #expect(transport.recorder.requests.isEmpty)
    }

    @Test(arguments: [true, false])
    func cancellationFromTransportIsCancelled(asURLError: Bool) async throws {
        let cancellation: any Error = asURLError ? URLError(.cancelled) : CancellationError()
        let client = try makeClient(StubTransport(failingWith: cancellation))

        let error = await sendFailure(client, Request<MockUser>.get("/users/1"))

        guard case .cancelled = error else {
            Issue.record("esperava .cancelled, veio \(String(describing: error))")
            return
        }
    }
}

// MARK: - Concorrência

@Suite(.tags(.networking))
struct APIClientConcurrencyTests {
    /// Chamado a partir do `MainActor`, o cliente não pode decodificar na thread principal.
    @Test
    @MainActor
    func decodingRunsOffTheCallersActor() async throws {
        let client = try makeClient(StubTransport(body: "{}"))

        let probe = try await client.send(Request<ThreadProbe>.get("/probe"))

        #expect(probe.decodedOnMainThread == false)
    }
}

// MARK: - Transporte padrão

@Suite(.tags(.networking))
struct URLSessionTransportTests {
    /// O transporte padrão tem de passar pelo `URLSession` recebido e devolver status e corpo reais.
    @Test
    func performsRequestThroughTheGivenSession() async throws {
        let token = UUID().uuidString
        let recorder = RequestRecorder()
        TestMockURLHandlerRegistry.shared.register(token: token) { request in
            recorder.record(request)
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: 201, httpVersion: "HTTP/1.1", headerFields: ["Location": "/users/1"])
            )
            return (response, Data(userJSON.utf8))
        }
        defer { TestMockURLHandlerRegistry.shared.unregister(token: token) }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TestMockURLProtocol.self]
        let client = APIClient(
            baseURL: try #require(URL(string: "https://api.test")),
            transport: URLSessionTransport(session: URLSession(configuration: configuration)),
            defaultHeaders: [TestMockURLProtocolConstants.mockTokenHeaderField: token]
        )

        let response = try await client.response(for: Request<MockUser>.post("/users"))

        #expect(response.value == MockUser(id: 1, name: "Ana", email: "ana@example.com"))
        #expect(response.statusCode == 201)
        #expect(response.header("Location") == "/users/1")
        #expect(recorder.requests.first?.url?.absoluteString == "https://api.test/users")
    }
}
