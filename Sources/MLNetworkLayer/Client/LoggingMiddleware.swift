public import Foundation
public import os

/// Regista uma linha por requisição: método, URL, status, duração e tamanho da resposta.
///
/// ```
/// GET https://api.example.com/v1/users → 200 in 12 ms, 1024 bytes
/// ```
///
/// Com `includeHeaders`, os cabeçalhos da requisição entram no log, e os que carregam credenciais
/// (`Authorization`, `Proxy-Authorization`, `Cookie`, `X-API-Key`) aparecem como `<redacted>`.
/// Corpos nunca são registados.
public struct LoggingMiddleware: Middleware {
    private static let sensitiveHeaders: Set<String> = ["authorization", "proxy-authorization", "cookie", "x-api-key"]

    private let includeHeaders: Bool
    private let log: @Sendable (String) -> Void

    /// Regista em `os.Logger`, no nível debug. A mensagem é marcada como privada: aparece no console do
    /// Xcode e sai como `<private>` nos logs do sistema.
    public init(
        logger: Logger = Logger(subsystem: "MLNetworkLayer", category: "HTTP"),
        includeHeaders: Bool = false
    ) {
        self.init(includeHeaders: includeHeaders) { message in
            logger.debug("\(message, privacy: .private)")
        }
    }

    /// Entrega cada linha a `log`, para quem usa outro sistema de log.
    public init(includeHeaders: Bool = false, log: @escaping @Sendable (String) -> Void) {
        self.includeHeaders = includeHeaders
        self.log = log
    }

    public func intercept(
        _ request: URLRequest,
        next: any HTTPTransport
    ) async throws -> TransportResponse {
        let start = ProcessInfo.processInfo.systemUptime
        let target = "\(request.httpMethod ?? "GET") \(request.url?.absoluteString ?? "")"

        do {
            let result = try await next.send(request)
            let summary = "\(result.response.statusCode) in \(Self.milliseconds(since: start)) ms, \(result.data.count) bytes"
            log("\(target) → \(summary)\(headerLines(of: request))")
            return result
        } catch {
            log("\(target) → failed in \(Self.milliseconds(since: start)) ms: \(error)\(headerLines(of: request))")
            throw error
        }
    }

    private static func milliseconds(since start: TimeInterval) -> Int {
        Int(((ProcessInfo.processInfo.systemUptime - start) * 1000).rounded())
    }

    private func headerLines(of request: URLRequest) -> String {
        guard includeHeaders, let headers = request.allHTTPHeaderFields else { return "" }
        return headers
            .sorted { $0.key < $1.key }
            .map { field, value in
                let shown = Self.sensitiveHeaders.contains(field.lowercased()) ? "<redacted>" : value
                return "\n  \(field): \(shown)"
            }
            .joined()
    }
}
