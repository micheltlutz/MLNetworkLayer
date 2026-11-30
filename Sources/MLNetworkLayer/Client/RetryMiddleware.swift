public import Foundation

/// Repete requisições idempotentes que falharam por motivo transitório, com espera exponencial.
///
/// - Repete: `GET`, `HEAD`, `PUT`, `DELETE` e `OPTIONS`, quando a resposta é 408, 429, 500, 502, 503 ou 504,
///   ou quando o transporte falha por timeout, perda de conexão ou DNS.
/// - Não repete: `POST` e `PATCH`, erros 4xx de cliente, erros permanentes de transporte e cancelamento.
///
/// A espera entre tentativas é `baseDelay`, depois o dobro, e assim por diante. Cancelar a `Task` durante a
/// espera interrompe as tentativas.
public struct RetryMiddleware: Middleware {
    private static let idempotentMethods: Set<String> = ["GET", "HEAD", "PUT", "DELETE", "OPTIONS"]
    private static let transientStatusCodes: Set<Int> = [408, 429, 500, 502, 503, 504]
    private static let transientErrorCodes: Set<URLError.Code> = [
        .timedOut, .networkConnectionLost, .notConnectedToInternet,
        .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed
    ]

    private let maxAttempts: Int
    private let baseDelay: TimeInterval
    private let sleep: @Sendable (TimeInterval) async throws -> Void

    /// - Parameters:
    ///   - maxAttempts: Total de tentativas, contando a primeira.
    ///   - baseDelay: Espera, em segundos, antes da segunda tentativa; dobra a cada nova tentativa.
    ///   - sleep: Como esperar. O padrão usa `Task.sleep`; em testes, registre o valor em vez de esperar.
    public init(
        maxAttempts: Int = 3,
        baseDelay: TimeInterval = 0.5,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    ) {
        self.maxAttempts = maxAttempts
        self.baseDelay = baseDelay
        self.sleep = sleep
    }

    public func intercept(
        _ request: URLRequest,
        next: any HTTPTransport
    ) async throws -> TransportResponse {
        guard Self.idempotentMethods.contains(request.httpMethod ?? "GET") else {
            return try await next.send(request)
        }

        var attempt = 1
        while true {
            do {
                let result = try await next.send(request)
                guard attempt < maxAttempts, Self.transientStatusCodes.contains(result.response.statusCode) else {
                    return result
                }
            } catch let error as URLError where attempt < maxAttempts && Self.transientErrorCodes.contains(error.code) {
                // Falha transitória de transporte: tenta de novo depois da espera.
            }

            try await sleep(baseDelay * pow(2, Double(attempt - 1)))
            attempt += 1
        }
    }
}
