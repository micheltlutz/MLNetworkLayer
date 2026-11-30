# ``MLNetworkLayer``

Camada de rede com `async`/`await`, rotas tipadas e erros tipados para as plataformas Apple.

## Visão geral

Descreva cada rota com ``Request`` e execute-a com ``APIClient``:

```swift
enum API {
    static var users: Request<[User]> { .get("/users") }
    static func delete(id: Int) -> Request<Void> { .delete("/users/\(id)") }
}

let client = APIClient(baseURL: URL(string: "https://api.example.com/v1")!)
let users = try await client.send(API.users)
```

- **Erros:** tudo o que o cliente lança é ``NetworkError``, com o corpo da resposta de erro e o `DecodingError` preservados.
- **Testes:** troque a rede por um ``HTTPTransport`` com respostas fixas.
- **Autenticação, retry e log:** entram como ``Middleware``, sem tocar nas rotas.
- **Concorrência:** rede e decodificação correm fora do actor de quem chama; veja <doc:ConcurrencyAndSafety>.
- **Versão:** ``MLNetworkLayerVersion/current``.

A API da linha 3.x (``NetworkManager``, ``RequestConfig``, ``ErrorHandler``) continua disponível, marcada como deprecated, e será removida na 5.0.

## Tópicos

### Cliente
- ``APIClient``
- ``Request``
- ``HTTPMethod``
- ``HTTPResponse``
- ``NetworkError``
- ``HTTPFailure``

### Transporte e middlewares
- ``HTTPTransport``
- ``URLSessionTransport``
- ``TransportResponse``
- ``Middleware``
- ``RetryMiddleware``
- ``LoggingMiddleware``

### Concorrência e segurança
- <doc:ConcurrencyAndSafety>

### Pacote
- ``MLNetworkLayerVersion``

### API antiga (deprecated)
- ``NetworkManager``
- ``NetworkManagerProtocol``
- ``RequestConfig``
- ``RequestConfigProtocol``
- ``NetworkRouteProtocol``
- ``ParameterEncoding``
- ``NetworkProviderType``
- ``NetworkErrors``
- ``NetworkErrorsProtocol``
- ``ErrorHandler``
- ``DefaultError``
- ``ResponseHeader``
- ``ResourceCreated``
