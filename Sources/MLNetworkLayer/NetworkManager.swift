public import Foundation

/// Orquestra requisições HTTP com `URLSession` e decodificação JSON.
///
/// ## Concorrência
/// - A API `async` é segura para chamadas concorrentes no mesmo `NetworkManager`: cada operação usa um
///   ``JSONDecoder`` próprio, evitando condições de corrida na decodificação.
/// - Cancelar a `Task` que aguarda a chamada cancela a requisição e lança `CancellationError`.
///
/// ## Sessão e `networkServiceType`
/// Se você omitir o parâmetro `session` no inicializador designado,
/// uma `URLSession` é criada com ``URLSessionConfiguration/default`` e o `networkServiceType` informado.
/// Se fornecer uma `URLSession` customizada, o `networkServiceType` do inicializador é ignorado.
@available(*, deprecated, message: "Use APIClient e Request<Response>. Será removido na 5.0.")
public final class NetworkManager: Sendable {
    private let session: URLSession

    /// Cria um gerenciador com sessão HTTP opcional.
    ///
    /// - Parameters:
    ///   - networkServiceType: Aplicado apenas quando `session` é `nil` (sessão criada internamente).
    ///   - session: Sessão existente, ou `nil` para criar uma padrão com `networkServiceType` aplicado.
    public init(
        networkServiceType: NSURLRequest.NetworkServiceType = .responsiveData,
        session: URLSession? = nil
    ) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.default
            configuration.networkServiceType = networkServiceType
            self.session = URLSession(configuration: configuration)
        }
    }

    private func makeJSONDecoder(dateStrategy: JSONDecoder.DateDecodingStrategy?) -> JSONDecoder {
        let decoder = JSONDecoder()
        if let dateStrategy {
            decoder.dateDecodingStrategy = dateStrategy
        }
        return decoder
    }

    /// Lança ``HTTPStatusFailure`` para qualquer status fora de 2xx, preservando o código real.
    private func validateStatusCode(with code: Int) throws(HTTPStatusFailure) {
        guard (200...299).contains(code) == false else { return }
        throw HTTPStatusFailure(
            statusCode: code,
            defaultError: NetworkErrors.HTTPErrors(rawValue: code) ?? NetworkErrors.requestFailure
        )
    }

    /// Monta o `URLRequest` ou devolve o ``ErrorHandler`` correspondente à falha de construção.
    private func makeURLRequest(with config: any RequestConfigProtocol) throws(ErrorHandler) -> URLRequest {
        do {
            return try config.createUrlRequest()
        } catch {
            switch error {
            case .invalidURL:
                throw ErrorHandler(defaultError: NetworkErrors.malformedUrl)
            case .invalidBody:
                throw ErrorHandler(defaultError: NetworkErrors.requestFailure)
            }
        }
    }

    /// Converte uma falha de transporte no erro entregue ao chamador.
    ///
    /// Cancelamento é devolvido como `CancellationError`, para não chegar ao app como erro apresentável.
    private func transportError(from error: any Error) -> any Error {
        if error is CancellationError {
            return error
        }
        switch (error as? URLError)?.code {
        case .cancelled?:
            return CancellationError()
        case .networkConnectionLost?:
            return ErrorHandler(defaultError: NetworkErrors.connectionLost)
        case .notConnectedToInternet?:
            return ErrorHandler(defaultError: NetworkErrors.notConnected)
        default:
            return ErrorHandler(defaultError: NetworkErrors.requestFailure)
        }
    }
}

/// Resposta HTTP fora de 2xx: status real e o erro que fornece a mensagem padrão.
@available(*, deprecated)
private struct HTTPStatusFailure: Error {
    let statusCode: Int
    let defaultError: any NetworkErrorsProtocol
}

// MARK: - NetworkManagerProtocol
@available(*, deprecated)
extension NetworkManager: NetworkManagerProtocol {
    @concurrent
    public func request<T: Decodable & Sendable, H: Decodable & Sendable>(with config: any RequestConfigProtocol) async throws -> (object: T, header: H?) {
        switch config.provider {
        case .network:
            return try await networkRequestAsync(with: config)
        case .stub:
            return try await stubRequestAsync(with: config)
        }
    }

    private func networkRequestAsync<T: Decodable & Sendable, H: Decodable & Sendable>(with config: any RequestConfigProtocol) async throws -> (object: T, header: H?) {
        let urlRequest = try makeURLRequest(with: config)

        do {
            let (data, response) = try await session.data(for: urlRequest)

            guard let httpResponse = response as? HTTPURLResponse else {
                throw NetworkErrors.unknownFailure
            }

            do {
                try validateStatusCode(with: httpResponse.statusCode)
            } catch {
                throw ErrorHandler(statusCode: error.statusCode, data: data, defaultError: error.defaultError)
            }

            let decoder = makeJSONDecoder(dateStrategy: config.dateDecodeStrategy)
            let objectHeader = try? decodeHeaderWith(decoder: decoder, object: H.self, data: httpResponse.allHeaderFields)

            let object = try decoder.decode(T.self, from: data.value)
            checkPrintDebugData(title: "Decoding", debug: config.debugMode, url: urlRequest.url?.absoluteString, data: data, curl: urlRequest.curlString)

            return (object: object, header: objectHeader)

        } catch let error as NetworkErrors {
            throw ErrorHandler(statusCode: error.code, data: nil, defaultError: error)
        } catch is DecodingError {
            throw ErrorHandler(defaultError: NetworkErrors.decoderFailure)
        } catch let error as ErrorHandler {
            throw error
        } catch {
            throw transportError(from: error)
        }
    }

    private func stubRequestAsync<T: Decodable & Sendable, H: Decodable & Sendable>(with config: any RequestConfigProtocol) async throws -> (object: T, header: H?) {
        let object: T = try loadStubObject(with: config)
        return (object: object, header: nil)
    }

    /// Carrega e decodifica o corpo do stub a partir do bundle (I/O síncrono).
    private func loadStubObject<T: Decodable & Sendable>(with config: any RequestConfigProtocol) throws -> T {
        guard let bundleClass = config.bundleClass else {
            throw ErrorHandler(defaultError: NetworkErrors.malformedUrl)
        }
        let bundle = Bundle(for: bundleClass)

        guard let stubURL = bundle.url(forResource: config.path, withExtension: "json") else {
            checkPrintDebugData(title: "File not found", debug: config.debugMode, url: config.path, data: nil, curl: nil)
            throw ErrorHandler(data: nil, defaultError: NetworkErrors.malformedUrl)
        }

        do {
            let jsonData = try Data(contentsOf: stubURL)
            let decoder = makeJSONDecoder(dateStrategy: config.dateDecodeStrategy)
            let object = try decoder.decode(T.self, from: jsonData.value)
            checkPrintDebugData(title: "Decoding Stub", debug: config.debugMode, url: stubURL.absoluteString, data: jsonData.value, curl: nil)
            return object
        } catch let error as DecodingError {
            checkPrintDebugData(title: "DecodingError", debug: config.debugMode, url: stubURL.absoluteString, data: nil, curl: nil)
            throw ErrorHandler(data: nil, defaultError: error)
        } catch let error as ErrorHandler {
            throw error
        } catch {
            checkPrintDebugData(title: "noData", debug: config.debugMode, url: stubURL.absoluteString, data: nil, curl: nil)
            throw ErrorHandler(data: nil, defaultError: NetworkErrors.noData)
        }
    }

    private func decodeHeaderWith<H: Decodable & Sendable>(decoder: JSONDecoder, object: H.Type, data: [AnyHashable: Any]) throws -> H? {
        try? decoder.decode(H.self, from: JSONSerialization.data(withJSONObject: data))
    }
}

// MARK: - Debug
@available(*, deprecated)
extension NetworkManager {
    private func checkPrintDebugData(title: String, debug: Bool, url: String?, data: Data?, curl: String?) {
        #if DEBUG
        if debug {
            printDebugData(title: title, url: url, data: data, curl: curl)
        }
        #endif
    }

    func printDebugData(title: String, url: String?, data: Data?, curl: String?) {
        print("---------------------------------------------------------------")
        print("🔬 - DEBUG MODE ON FOR: \(title) - 🔬")
        print("📡 URL: \(url ?? "No URL passaed")")
        print(data?.toString() ?? "No Data passed")
        print(curl ?? "No curl command passed")
        print("---------------------------------------------------------------")
    }
}
