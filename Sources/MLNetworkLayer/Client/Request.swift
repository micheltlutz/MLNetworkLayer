public import Foundation

/// Descreve uma chamada HTTP e carrega, no tipo, o que ela devolve.
///
/// ```swift
/// enum API {
///     static var users: Request<[User]> { .get("/users") }
///     static func create(_ payload: NewUser) -> Request<User> { .post("/users", body: payload) }
///     static func delete(id: Int) -> Request<Void> { .delete("/users/\(id)") }
/// }
/// ```
///
/// `Response` é só um marcador de tipo: use `Void` para respostas sem corpo.
public struct Request<Response>: Sendable {
    /// Método HTTP.
    public var method: HTTPMethod

    /// Caminho relativo à `baseURL` do ``APIClient``, sem percent-encoding (por exemplo `/users/1`).
    public var path: String

    /// Itens de query string.
    public var query: [URLQueryItem]

    /// Cabeçalhos desta requisição; prevalecem sobre os cabeçalhos padrão do cliente.
    public var headers: [String: String]

    /// Corpo, codificado em JSON pelo encoder do cliente.
    public var body: (any Encodable & Sendable)?

    public init(
        _ method: HTTPMethod,
        _ path: String,
        query: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: (any Encodable & Sendable)? = nil
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
        self.body = body
    }

    public static func get(_ path: String, query: [URLQueryItem] = []) -> Self {
        Self(.get, path, query: query)
    }

    public static func post(_ path: String, body: (any Encodable & Sendable)? = nil) -> Self {
        Self(.post, path, body: body)
    }

    public static func put(_ path: String, body: (any Encodable & Sendable)? = nil) -> Self {
        Self(.put, path, body: body)
    }

    public static func patch(_ path: String, body: (any Encodable & Sendable)? = nil) -> Self {
        Self(.patch, path, body: body)
    }

    public static func delete(_ path: String) -> Self {
        Self(.delete, path)
    }
}
