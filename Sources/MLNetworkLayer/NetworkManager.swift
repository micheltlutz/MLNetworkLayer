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
public final class NetworkManager: Sendable {
    private let session: URLSession
    private let queue: DispatchQueue

    /// Cria um gerenciador com fila de entrega para callbacks legados e sessão HTTP opcional.
    ///
    /// - Parameters:
    ///   - queue: Fila usada para invocar o `completion` da API baseada em callback.
    ///   - networkServiceType: Aplicado apenas quando `session` é `nil` (sessão criada internamente).
    ///   - session: Sessão existente, ou `nil` para criar uma padrão com `networkServiceType` aplicado.
    public init(
        queue: DispatchQueue = DispatchQueue.main,
        networkServiceType: NSURLRequest.NetworkServiceType = .responsiveData,
        session: URLSession? = nil
    ) {
        self.queue = queue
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
private struct HTTPStatusFailure: Error {
    let statusCode: Int
    let defaultError: any NetworkErrorsProtocol
}

// MARK: - NetworkManagerProtocol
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

    @available(*, deprecated, message: "Use async/await version: request(with:) async throws -> (T, H?)")
    public func request<T: Decodable & Sendable, H: Decodable & Sendable>(
        with config: any RequestConfigProtocol,
        completion: @escaping @Sendable (Result<(object: T, header: H?), ErrorHandler>) -> Void
    ) {
        switch config.provider {
        case .network:
            networkRequest(with: config, completion: completion)

        case .stub:
            queue.async { [self] in
                stubRequest(with: config) { (result: Result<T, ErrorHandler>) in
                    switch result {
                    case .success(let object):
                        completion(.success((object: object, header: nil)))
                    case .failure(let error):
                        completion(.failure(error))
                    }
                }
            }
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

    /// Carrega e decodifica o corpo do stub a partir do bundle (I/O síncrono; use apenas no caminho `async` do manager).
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

    private func networkRequest<T: Decodable & Sendable, H: Decodable & Sendable>(
        with config: any RequestConfigProtocol,
        completion: @escaping @Sendable (Result<(object: T, header: H?), ErrorHandler>) -> Void
    ) {
        let urlRequest: URLRequest
        do {
            urlRequest = try makeURLRequest(with: config)
        } catch {
            completion(.failure(error))
            return
        }

        // swiftlint:disable closure_body_length
        let task = session.dataTask(with: urlRequest) { data, response, sessionError in
            self.queue.async {
                do {
                    if let sessionError {
                        try self.checkErrorCodeWith(sessionError)
                    } else if let response = response as? HTTPURLResponse {
                        try self.validateStatusCode(with: response.statusCode)

                        let decoder = self.makeJSONDecoder(dateStrategy: config.dateDecodeStrategy)
                        let objectHeader = try? self.decodeHeaderWith(decoder: decoder, object: H.self, data: response.allHeaderFields)

                        guard let data else {
                            throw NetworkErrors.noData
                        }

                        let object = try decoder.decode(T.self, from: data.value)
                        self.checkPrintDebugData(title: "Decoding", debug: config.debugMode, url: urlRequest.url?.absoluteString, data: data, curl: urlRequest.curlString)
                        completion(.success((object: object, header: objectHeader)))
                    } else {
                        throw NetworkErrors.unknownFailure
                    }
                } catch let error as NetworkErrors {
                    self.genericCatchError(urlRequest: urlRequest, data: data, error: error, config: config, completion: completion)
                } catch let failure as HTTPStatusFailure {
                    self.genericCatchError(
                        urlRequest: urlRequest,
                        data: data,
                        statusCode: failure.statusCode,
                        error: failure.defaultError,
                        config: config,
                        completion: completion
                    )
                } catch is DecodingError {
                    self.genericCatchError(urlRequest: urlRequest, data: data, error: NetworkErrors.decoderFailure, config: config, completion: completion)
                } catch {
                    self.genericCatchError(urlRequest: urlRequest, data: data, error: NetworkErrors.unknownFailure, config: config, completion: completion)
                }
            }
        }

        task.resume()
    }

    private func stubRequest<T: Decodable & Sendable>(
        with config: any RequestConfigProtocol,
        completion: @escaping @Sendable (Result<T, ErrorHandler>) -> Void
    ) {
        do {
            let object: T = try loadStubObject(with: config)
            completion(.success(object))
        } catch let error as ErrorHandler {
            completion(.failure(error))
        } catch {
            completion(.failure(ErrorHandler(data: nil, defaultError: NetworkErrors.noData)))
        }
    }

    private func decodeHeaderWith<H: Decodable & Sendable>(decoder: JSONDecoder, object: H.Type, data: [AnyHashable: Any]) throws -> H? {
        try? decoder.decode(H.self, from: JSONSerialization.data(withJSONObject: data))
    }

    @available(*, deprecated, message: "Use async/await API instead. This method will be removed in version 4.0")
    public func receive(on queue: DispatchQueue) -> Self {
        return self
    }
}

// MARK: - Completion error Extension
extension NetworkManager {
    private func checkPrintDebugData(title: String, debug: Bool, url: String?, data: Data?, curl: String?) {
        #if DEBUG
        if debug {
            self.printDebugData(title: title, url: url, data: data, curl: curl)
        }
        #endif
    }

    private func checkErrorCodeWith(_ error: any Error) throws {
        if error._code == NetworkErrors.connectionLost.code {
            throw NetworkErrors.connectionLost
        } else if error._code == NetworkErrors.notConnected.code {
            throw NetworkErrors.notConnected
        } else {
            throw NetworkErrors.requestFailure
        }
    }

    private func genericCatchError<T, R>(
        urlRequest: URLRequest,
        data: Data?,
        statusCode: Int? = nil,
        error: R,
        config: any RequestConfigProtocol,
        completion: @escaping @Sendable (Result<T, ErrorHandler>) -> Void
    ) where R: NetworkErrorsProtocol {
        #if DEBUG
        if config.debugMode {
            self.printDebugData(title: String(describing: R.self),
                                url: urlRequest.url?.absoluteString,
                                data: data,
                                curl: urlRequest.curlString)
        }
        #endif
        completion(.failure(ErrorHandler(statusCode: statusCode ?? error.code, data: data, defaultError: error)))
    }
}

// MARK: - Debug Extension
extension NetworkManager {
    func printDebugData(title: String, url: String?, data: Data?, curl: String?) {
        print("---------------------------------------------------------------")
        print("🔬 - DEBUG MODE ON FOR: \(title) - 🔬")
        print("📡 URL: \(url ?? "No URL passaed")")
        print(data?.toString() ?? "No Data passed")
        print(curl ?? "No curl command passed")
        print("---------------------------------------------------------------")
    }
}
