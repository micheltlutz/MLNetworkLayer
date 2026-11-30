public import Foundation

/// Repete requisições idempotentes que falharam por motivo transitório, com espera exponencial.
///
/// - Repete: `GET`, `HEAD`, `PUT`, `DELETE` e `OPTIONS`, quando a resposta é 408, 429, 500, 502, 503 ou 504,
///   ou quando o transporte falha por timeout, perda de conexão ou DNS.
/// - Não repete: `POST` e `PATCH`, erros 4xx de cliente, erros permanentes de transporte e cancelamento.
///
/// A espera entre tentativas é `baseDelay`, depois o dobro, e assim por diante, até o teto `maxDelay`.
/// Cancelar a `Task` durante a espera interrompe as tentativas.
public struct RetryMiddleware: Middleware {
    private static let idempotentMethods: Set<String> = ["GET", "HEAD", "PUT", "DELETE", "OPTIONS"]
    private static let transientStatusCodes: Set<Int> = [408, 429, 500, 502, 503, 504]
    private static let transientErrorCodes: Set<URLError.Code> = [
        .timedOut, .networkConnectionLost, .notConnectedToInternet,
        .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed
    ]

    private let maxAttempts: Int
    private let baseDelay: TimeInterval
    private let maxDelay: TimeInterval
    private let sleep: @Sendable (TimeInterval) async throws -> Void

    /// - Parameters:
    ///   - maxAttempts: Total de tentativas, contando a primeira.
    ///   - baseDelay: Espera, em segundos, antes da segunda tentativa; dobra a cada nova tentativa.
    ///     Valores negativos ou não finitos contam como zero.
    ///   - maxDelay: Teto, em segundos, para a espera entre duas tentativas.
    ///   - sleep: Como esperar. Sem valor, usa `Task.sleep`; em testes, registre o valor em vez de esperar.
    public init(
        maxAttempts: Int = 3,
        baseDelay: TimeInterval = 0.5,
        maxDelay: TimeInterval = 30,
        sleep: (@Sendable (TimeInterval) async throws -> Void)? = nil
    ) {
        self.maxAttempts = maxAttempts
        self.baseDelay = Self.sanitized(baseDelay)
        self.maxDelay = Self.sanitized(maxDelay)
        self.sleep = sleep ?? Self.taskSleep
    }

    /// Segundos válidos para esperar: finitos e não negativos.
    private static func sanitized(_ seconds: TimeInterval) -> TimeInterval {
        seconds.isFinite ? max(0, seconds) : 0
    }

    private static func taskSleep(_ seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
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

            try await sleep(min(baseDelay * pow(2, Double(attempt - 1)), maxDelay))
            attempt += 1
        }
    }
}
