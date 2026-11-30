public import Foundation

/// Valor decodificado junto com a resposta HTTP de onde veio.
public struct HTTPResponse<Value> {
    /// Corpo decodificado.
    public let value: Value

    /// Resposta original.
    public let http: HTTPURLResponse

    public init(value: Value, http: HTTPURLResponse) {
        self.value = value
        self.http = http
    }

    /// Status HTTP.
    public var statusCode: Int { http.statusCode }

    /// Valor de um cabeçalho, sem diferenciar maiúsculas de minúsculas.
    public func header(_ name: String) -> String? {
        http.value(forHTTPHeaderField: name)
    }
}

extension HTTPResponse: Sendable where Value: Sendable {}
