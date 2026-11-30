public import Foundation

/// Intercepta cada requisição do ``APIClient``, em volta do transporte.
///
/// `next` é o resto da cadeia: os middlewares seguintes e, por fim, o transporte. Um middleware pode alterar
/// a requisição antes de chamar `next.send` (autenticação), agir sobre o resultado (log, retry) ou responder
/// sem chamá-lo (cache). Recebe a resposta crua: a validação do status e a decodificação acontecem depois
/// da cadeia.
///
/// ```swift
/// struct BearerAuth: Middleware {
///     let token: @Sendable () async throws -> String
///
///     func intercept(_ request: URLRequest, next: any HTTPTransport) async throws -> TransportResponse {
///         var request = request
///         request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
///         return try await next.send(request)
///     }
/// }
/// ```
public protocol Middleware: Sendable {
    func intercept(_ request: URLRequest, next: any HTTPTransport) async throws -> TransportResponse
}

/// O resto da cadeia a partir de um ponto: os middlewares que faltam e, no fim, o transporte.
struct MiddlewareChain: HTTPTransport {
    let middlewares: ArraySlice<any Middleware>
    let transport: any HTTPTransport

    func send(_ request: URLRequest) async throws -> TransportResponse {
        guard let first = middlewares.first else {
            return try await transport.send(request)
        }
        let rest = MiddlewareChain(middlewares: middlewares.dropFirst(), transport: transport)
        return try await first.intercept(request, next: rest)
    }
}
