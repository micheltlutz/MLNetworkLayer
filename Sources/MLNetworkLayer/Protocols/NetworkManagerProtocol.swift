/// Contrato para executar requisições de rede.
///
/// Os tipos decodificados `T` e `H` devem ser ``Sendable`` para uso seguro com concorrência estrita.
@available(*, deprecated, message: "Use APIClient e Request<Response>. Será removido na 5.0.")
public protocol NetworkManagerProtocol: AnyObject, Sendable {
    /// Executa a requisição e lança ``ErrorHandler`` em caso de falha.
    ///
    /// Se a `Task` que a aguarda for cancelada (fluxo rede), lança `CancellationError`.
    /// Rede e decodificação correm fora do actor de quem chama.
    @concurrent
    func request<T: Decodable & Sendable, H: Decodable & Sendable>(
        with config: any RequestConfigProtocol
    ) async throws -> (object: T, header: H?)
}
