public import Foundation

/// Executa ``Request`` contra uma `baseURL`, com cabeçalhos e codificadores configurados uma vez.
///
/// ```swift
/// let client = APIClient(baseURL: URL(string: "https://api.example.com")!)
/// let users = try await client.send(API.users)
/// try await client.send(API.delete(id: 1))
/// ```
///
/// ## Concorrência
/// O cliente é um valor imutável e ``Sendable``. Rede e decodificação correm fora do actor de quem chama;
/// por isso, em módulos com `MainActor` como isolamento padrão, declare os modelos como `nonisolated struct`.
public struct APIClient: Sendable {
    /// Raiz de todas as requisições; pode incluir um prefixo de caminho (por exemplo `/v1`).
    public let baseURL: URL

    /// Cabeçalhos enviados em toda requisição.
    public let defaultHeaders: [String: String]

    /// Middlewares em volta do transporte.
    private let pipeline: MiddlewareChain
    private let makeDecoder: @Sendable () -> JSONDecoder
    private let makeEncoder: @Sendable () -> JSONEncoder

    /// - Parameters:
    ///   - baseURL: URL com esquema e host; pode incluir um prefixo de caminho.
    ///   - transport: Quem executa o `URLRequest`. Em testes, um transporte com respostas fixas.
    ///   - middlewares: Cadeia em volta do transporte; o primeiro é o mais externo.
    ///   - defaultHeaders: Cabeçalhos de toda requisição; os de cada ``Request`` prevalecem.
    ///   - decoder: Cria o `JSONDecoder` usado em cada resposta.
    ///   - encoder: Cria o `JSONEncoder` usado em cada corpo.
    public init(
        baseURL: URL,
        transport: any HTTPTransport = URLSessionTransport(),
        middlewares: [any Middleware] = [],
        defaultHeaders: [String: String] = [:],
        decoder: @escaping @Sendable () -> JSONDecoder = { JSONDecoder() },
        encoder: @escaping @Sendable () -> JSONEncoder = { JSONEncoder() }
    ) {
        self.baseURL = baseURL
        self.pipeline = MiddlewareChain(middlewares: middlewares[...], transport: transport)
        self.defaultHeaders = defaultHeaders
        self.makeDecoder = decoder
        self.makeEncoder = encoder
    }

    /// Executa a requisição e devolve o corpo decodificado.
    @concurrent
    public func send<T: Decodable>(_ request: Request<T>) async throws(NetworkError) -> T {
        try await response(for: request).value
    }

    /// Executa uma requisição sem corpo de resposta (por exemplo 204).
    @concurrent
    public func send(_ request: Request<Void>) async throws(NetworkError) {
        _ = try await perform(request)
    }

    /// Executa a requisição e devolve o corpo decodificado com status e cabeçalhos.
    @concurrent
    public func response<T: Decodable>(for request: Request<T>) async throws(NetworkError) -> HTTPResponse<T> {
        let result = try await perform(request)
        do {
            let value = try makeDecoder().decode(T.self, from: result.data)
            return HTTPResponse(value: value, urlResponse: result.response)
        } catch let error as DecodingError {
            throw .decoding(error, body: result.data)
        } catch {
            throw .unknown(error)
        }
    }

    /// Executa uma requisição sem corpo de resposta e devolve o status e os cabeçalhos
    /// (por exemplo o `Location` de um 201). O corpo, se houver, é ignorado.
    @concurrent
    public func response(for request: Request<Void>) async throws(NetworkError) -> HTTPResponse<Void> {
        let result = try await perform(request)
        return HTTPResponse(value: (), urlResponse: result.response)
    }

    private func perform<T>(_ request: Request<T>) async throws(NetworkError) -> TransportResponse {
        let urlRequest = try makeURLRequest(for: request)

        let result: TransportResponse
        do {
            try Task.checkCancellation()
            result = try await pipeline.send(urlRequest)
        } catch {
            throw Self.networkError(from: error)
        }

        guard (200..<300).contains(result.response.statusCode) else {
            throw .http(HTTPFailure(urlResponse: result.response, body: result.data))
        }
        return result
    }

    private static func networkError(from error: any Error) -> NetworkError {
        switch error {
        case is CancellationError:
            .cancelled
        case let error as URLError where error.code == .cancelled:
            .cancelled
        case let error as URLError:
            .transport(error)
        default:
            .unknown(error)
        }
    }

    private func makeURLRequest<T>(for request: Request<T>) throws(NetworkError) -> URLRequest {
        guard
            var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: true),
            components.scheme?.isEmpty == false,
            components.host?.isEmpty == false
        else {
            throw .invalidURL(baseURL: baseURL, path: request.path)
        }

        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        let path = request.path.hasPrefix("/") ? request.path : "/" + request.path
        components.path = basePath + path

        if request.query.isEmpty == false {
            components.queryItems = (components.queryItems ?? []) + request.query
            // `URLComponents` não codifica "+", que os servidores leem como espaço.
            components.percentEncodedQuery = components.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }

        guard let url = components.url else {
            throw .invalidURL(baseURL: baseURL, path: request.path)
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")

        if let body = request.body {
            do {
                urlRequest.httpBody = try makeEncoder().encode(body)
            } catch {
                throw .encoding(error)
            }
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        // Em dois passos: `setValue` não diferencia maiúsculas, então o cabeçalho da requisição substitui
        // o padrão mesmo escrito de outra forma.
        for (field, value) in defaultHeaders {
            urlRequest.setValue(value, forHTTPHeaderField: field)
        }
        for (field, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: field)
        }
        return urlRequest
    }
}
