public import Foundation

/// Valor decodificado junto com a resposta HTTP de onde veio.
public struct HTTPResponse<Value> {
    /// Corpo decodificado.
    public let value: Value

    /// Resposta original.
    public let urlResponse: HTTPURLResponse

    public init(value: Value, urlResponse: HTTPURLResponse) {
        self.value = value
        self.urlResponse = urlResponse
    }

    /// Status HTTP.
    public var statusCode: Int { urlResponse.statusCode }

    /// Valor de um cabeçalho, sem diferenciar maiúsculas de minúsculas.
    public func header(_ name: String) -> String? {
        urlResponse.value(forHTTPHeaderField: name)
    }
}

extension HTTPResponse: Sendable where Value: Sendable {}
