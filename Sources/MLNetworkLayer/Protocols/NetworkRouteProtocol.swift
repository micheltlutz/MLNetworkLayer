import Foundation

/// Abstração de rota que expõe uma ``RequestConfigProtocol`` (útil em camadas de domínio ou MVVM).
@available(*, deprecated, message: "Use APIClient e Request<Response>. Será removido na 5.0.")
public protocol NetworkRouteProtocol: Sendable {
    /// Configuração usada para montar a requisição.
    var config: any RequestConfigProtocol { get }
}
