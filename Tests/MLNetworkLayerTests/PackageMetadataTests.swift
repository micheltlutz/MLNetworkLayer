import Testing
import MLNetworkLayer

struct PackageMetadataTests {
    /// Nenhum tipo público pode ter o nome do módulo: isso impediria qualificar `MLNetworkLayer.Request`
    /// num app que já tenha um tipo `Request`.
    @Test
    func moduleQualifiedNamesResolveToTheModule() {
        let request: MLNetworkLayer.Request<Void> = .get("/health")
        #expect(request.path == "/health")
    }
}
