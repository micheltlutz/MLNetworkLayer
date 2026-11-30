public import Foundation

/// Descreve host, caminho, método, parâmetros e opções de decodificação para uma chamada HTTP.
///
/// Implementações típicas incluem ``RequestConfig``. O protocolo é ``Sendable``; implementações com
/// `[String: Any]` costumam usar `@unchecked Sendable` com contrato de imutabilidade durante a requisição.
@available(*, deprecated, message: "Use APIClient e Request<Response>. Será removido na 5.0.")
public protocol RequestConfigProtocol: Sendable {
    /// Esquema da URL (`http`, `https`).
    var scheme: String { get }

    /// Host do servidor.
    var host: String { get }

    /// Caminho do endpoint (por exemplo `/v1/users`).
    var path: String { get }

    /// Porta opcional.
    var port: Int? { get }

    /// Método HTTP.
    var method: HTTPMethod { get }

    /// Parâmetros de URL ou corpo, conforme ``ParameterEncoding``.
    var parameters: [String: Any] { get set }

    /// Cabeçalhos HTTP adicionais.
    var headers: [String: String] { get }

    /// Estratégia opcional de datas para ``JSONDecoder``.
    var dateDecodeStrategy: JSONDecoder.DateDecodingStrategy? { get }

    /// Como `parameters` são serializados (query ou JSON no corpo).
    var parametersEncoding: ParameterEncoding { get }

    /// Quando `true`, em builds de debug o manager pode registrar URL e payload.
    var debugMode: Bool { get }

    /// Origem da resposta: rede real ou arquivo stub no bundle.
    var provider: NetworkProviderType { get set }

    /// Classe usada para localizar o bundle em requisições `.stub`.
    var bundleClass: AnyClass? { get set }
}

/// Motivo pelo qual um ``RequestConfigProtocol`` não pôde virar `URLRequest`.
enum RequestBuildFailure: Error {
    /// Esquema, host, caminho ou porta não formam uma URL válida.
    case invalidURL
    /// `parameters` contém valores que não são JSON (por exemplo `UUID` ou `Date`).
    case invalidBody
}

@available(*, deprecated)
extension RequestConfigProtocol {
    /// Monta um `URLRequest` a partir dos campos do protocolo.
    func createUrlRequest() throws(RequestBuildFailure) -> URLRequest {
        var urlComponents = URLComponents()
        urlComponents.scheme = scheme
        urlComponents.host = host
        urlComponents.path = path
        urlComponents.port = port

        guard let url = urlComponents.url else { throw .invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue

        if parameters.isEmpty == false {
            switch parametersEncoding {
            case .url:
                urlComponents.setQueryItems(with: parameters)
                request.url = urlComponents.url
                request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")

            case .body:
                // `JSONSerialization` lança exceção Objective-C para objetos inválidos; validar antes.
                guard
                    JSONSerialization.isValidJSONObject(parameters),
                    let body = try? JSONSerialization.data(withJSONObject: parameters, options: [])
                else { throw .invalidBody }
                request.httpBody = body
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }

        request.allHTTPHeaderFields = headers

        return request
    }
}
