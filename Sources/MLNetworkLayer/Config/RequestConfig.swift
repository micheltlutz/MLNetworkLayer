public import Foundation

/// Implementação padrão de ``RequestConfigProtocol`` para montar URLs e parâmetros.
///
/// ## Concorrência
/// O tipo é marcado como ``Sendable`` de forma não verificada (`@unchecked`) porque armazena
/// `[String: Any]` e `AnyClass?`, que o compilador não trata como enviáveis entre isolamentos.
/// Trate cada instância como **imutável durante a requisição**: não altere `parameters` ou
/// `bundleClass` em paralelo enquanto uma chamada a ``NetworkManager`` está em curso; para
/// novas requisições, prefira cópias ou valores novos.
public struct RequestConfig: RequestConfigProtocol, @unchecked Sendable {
    /// The config's base `SCHEME` http, https.
    public var scheme: String

    /// The base host form Request
    public var host: String

    /// The endpoint path to complete url for request
    public var path: String
    
    /// The endpoint port to complete url for request
    public var port: Int?

    /// The `HTTPMethod` `(.connect, .delete, .get, .head, .options, .patch, .post, .put, .trace)` default `.get`
    public var method: HTTPMethod

    /// The `[String: Any]` parameters
    public var parameters: [String: Any]

    /// The `[String: String]` headers
    public var headers: [String: String]

    /// The `JSONDecoder.DateDecodingStrategy`
    public var dateDecodeStrategy: JSONDecoder.DateDecodingStrategy?

    /// The request `parametersEncoding` `.url` or `.body`
    public var parametersEncoding: ParameterEncoding

    /// Sample data to stub request: * not used now is utils for UnitTests
    public var sampleData: Data?

    /// Flag to print debug info in console
    public var debugMode: Bool

    /// indicates which data provider will be used.
    public var provider: NetworkProviderType

    /// Provides a bundle class for provider use with stub
    public var bundleClass: AnyClass?

    /**
     Initializes a new `RequestConfig`

        - Parameters:
           - scheme The config's base `SCHEME` http, https.
           - host: The base host form Request default value global config constant `linkServerRaw`
           - path: The endpoint path to complete url for request
           - port: The endpoint port to complete url for request
           - provider: The data provider `(.network, .stub)`
           - method: The `HTTPMethod` `(.connect, .delete, .get, .head, .options, .patch, .post, .put, .trace)` default `.get`
           - encoding: The request `parametersEncoding` `.url` or `.body` default `.url`
           - parameters: The `[String: Any]` parameters default `[:]`
           - headers: The `[String: String]` headers default `[:]`
           - bundleClass: The bundleClass `AnyClass`  default is nil
           - dateDecodeStrategy: The `JSONDecoder.DateDecodingStrategy` default `nil`
           - debugMode: Toggle debug mode default `false`
    */
    public init(scheme: String = "https",
                host: String,
                path: String,
                port: Int? = nil,
                provider: NetworkProviderType = .network,
                method: HTTPMethod = .get,
                encoding: ParameterEncoding = .url,
                parameters: [String: Any] = [:],
                headers: [String: String] = [:],
                bundleClass: AnyClass? = nil,
                dateDecodeStrategy: JSONDecoder.DateDecodingStrategy? = nil,
                debugMode: Bool = false) {
        self.scheme = scheme
        self.host = host
        self.path = path
        self.port = port
        self.provider = provider
        self.method = method
        self.parameters = parameters
        self.headers = headers
        self.bundleClass = bundleClass
        self.dateDecodeStrategy = dateDecodeStrategy
        self.parametersEncoding = encoding
        self.debugMode = debugMode

        if provider == .stub && bundleClass == nil {
            assertionFailure("To use .stub network provide a bundleClass")
        }
    }
}
