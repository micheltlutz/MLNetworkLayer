public import Foundation

/// Tudo o que ``APIClient`` pode lançar.
///
/// A biblioteca não traz texto para o usuário: cada caso carrega os dados para o app decidir o que mostrar.
public enum NetworkError: Error, Sendable {
    /// `baseURL` e `path` não formam uma URL com esquema e host.
    case invalidURL(baseURL: URL, path: String)

    /// O corpo da requisição não pôde ser codificado.
    case encoding(any Error)

    /// Falha antes de haver resposta HTTP: sem conexão, timeout, DNS, TLS…
    case transport(URLError)

    /// O servidor respondeu com status fora de 2xx.
    case http(HTTPFailure)

    /// A resposta chegou, mas não pôde ser decodificada no tipo pedido.
    case decoding(DecodingError, body: Data)

    /// A tarefa que aguardava a requisição foi cancelada.
    case cancelled

    /// Erro de um transporte próprio que não se encaixa nos casos acima.
    case unknown(any Error)

    /// Status HTTP, quando o erro é ``http(_:)``.
    public var statusCode: Int? {
        if case .http(let failure) = self { failure.statusCode } else { nil }
    }
}

/// Resposta HTTP fora de 2xx, com o corpo intacto.
public struct HTTPFailure: Sendable {
    /// Resposta original.
    public let urlResponse: HTTPURLResponse

    /// Corpo devolvido pelo servidor.
    public let body: Data

    public init(urlResponse: HTTPURLResponse, body: Data) {
        self.urlResponse = urlResponse
        self.body = body
    }

    /// Status HTTP.
    public var statusCode: Int { urlResponse.statusCode }

    /// Valor de um cabeçalho, sem diferenciar maiúsculas de minúsculas.
    public func header(_ name: String) -> String? {
        urlResponse.value(forHTTPHeaderField: name)
    }

    /// Decodifica o corpo no formato de erro do app; `nil` se o corpo não tiver esse formato.
    public func decode<E: Decodable>(_ type: E.Type, decoder: JSONDecoder = JSONDecoder()) -> E? {
        try? decoder.decode(type, from: body)
    }
}
