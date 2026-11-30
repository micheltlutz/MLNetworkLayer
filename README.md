<p align="center">
  <img src="plugins/ml-network-layer/icon.png" width="128" height="128" alt="Ícone do MLNetworkLayer: três camadas empilhadas com um grafo de rede no topo">
</p>

# MLNetworkLayer

[![Swift](https://img.shields.io/badge/Swift-6.2-orange.svg)](https://swift.org)
[![Platform](https://img.shields.io/badge/Platform-iOS%20%7C%20macOS%20%7C%20tvOS%20%7C%20watchOS%20%7C%20visionOS-lightgrey.svg)](https://developer.apple.com)
[![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Version](https://img.shields.io/badge/Version-5.0.0-green.svg)](https://github.com/micheltlutz/ml-network-layer/releases)

Camada de rede para apps Apple, com rotas tipadas, `async`/`await` e erros tipados. Sem dependências externas.

- **Rotas tipadas:** cada `Request<Response>` carrega o tipo que devolve; a chamada não precisa de anotação.
- **Erro único:** tudo o que o cliente lança é `NetworkError`, com o corpo da resposta de erro preservado.
- **Corpo `Encodable`** e query com `URLQueryItem`, em vez de dicionários `[String: Any]`.
- **Testes sem rede:** troque o transporte por um com respostas fixas.
- **Middlewares** para autenticação, retry e log, sem tocar nas rotas.
- **Swift 6.2**, concorrência estrita: rede e decodificação fora do actor de quem chama.

## Requisitos

- iOS 15 / macOS 12 / tvOS 15 / watchOS 8 / visionOS 1
- Xcode 26+ e Swift 6.2+

A linha 3.0.x continua compatível com Xcode 16 / Swift 6.0.

## Instalação

No `Package.swift`:

```swift ignore
dependencies: [
    .package(url: "https://github.com/micheltlutz/ml-network-layer.git", from: "5.0.0")
],
targets: [
    .target(
        name: "App",
        dependencies: [.product(name: "MLNetworkLayer", package: "ml-network-layer")]
    )
]
```

No Xcode: **File → Add Package Dependencies…** e cole a URL do repositório.

O repositório se chama `ml-network-layer`; o produto e o módulo continuam `MLNetworkLayer` (`import MLNetworkLayer`). A URL antiga, `.../MLNetworkLayer`, segue redirecionando.

## Início rápido

```swift
import Foundation
import MLNetworkLayer

struct User: Codable, Sendable {
    let id: Int
    let name: String
}

struct NewUser: Encodable, Sendable {
    let name: String
}

// Cada rota carrega o tipo que devolve.
enum API {
    static var users: Request<[User]> { .get("/users") }
    static func user(id: Int) -> Request<User> { .get("/users/\(id)") }
    static func create(_ payload: NewUser) -> Request<User> { .post("/users", body: payload) }
    static func delete(id: Int) -> Request<Void> { .delete("/users/\(id)") }
}

let client = APIClient(baseURL: URL(string: "https://api.example.com/v1")!)

let users = try await client.send(API.users)
let created = try await client.send(API.create(NewUser(name: "Ana")))
try await client.send(API.delete(id: created.id))
```

`Request<Void>` é para respostas sem corpo, como 204.

## Rotas

O caminho é relativo à `baseURL` do cliente. Query entra como `URLQueryItem`; cabeçalhos de uma rota prevalecem sobre os do cliente.

```swift
extension API {
    static func search(_ term: String, page: Int) -> Request<[User]> {
        .get("/users", query: [
            URLQueryItem(name: "q", value: term),
            URLQueryItem(name: "page", value: String(page))
        ])
    }

    static func localizedUser(id: Int) -> Request<User> {
        var request = Request<User>.get("/users/\(id)")
        request.headers["Accept-Language"] = "pt-BR"
        return request
    }
}
```

## Cliente

Base URL, cabeçalhos padrão e codificadores são configurados uma vez. Encoder e decoder entram como fábricas, criadas a cada requisição.

```swift
let configuredClient = APIClient(
    baseURL: URL(string: "https://api.example.com/v1")!,
    defaultHeaders: ["X-Client": "ios"],
    decoder: {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    },
    encoder: {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
)
```

Quando precisar do status ou de um cabeçalho da resposta, use `response(for:)`:

```swift
let response = try await configuredClient.response(for: API.create(NewUser(name: "Bia")))
print(response.statusCode, response.header("Location") ?? "", response.value.id)
```

Rotas `Request<Void>` também são aceitas: o resultado traz só o status e os cabeçalhos.

```swift
let removal = try await configuredClient.response(for: API.delete(id: 7))
print(removal.statusCode, removal.header("X-Request-ID") ?? "")
```

## Erros

`send` declara `throws(NetworkError)`: dentro do `catch`, `error` já tem o tipo certo e o `switch` é exaustivo.

```swift
// O formato do corpo de erro é do seu servidor; a biblioteca só entrega os bytes.
struct APIErrorBody: Decodable {
    let reason: String?
}

@MainActor
func loadUsers() async -> [User] {
    do {
        return try await client.send(API.users)
    } catch {
        switch error {
        case .http(let failure) where failure.statusCode == 401:
            print("sessão expirada")
        case .http(let failure):
            print(failure.statusCode, failure.decode(APIErrorBody.self)?.reason ?? "")
        case .transport(let urlError):
            print("sem resposta do servidor:", urlError.code)
        case .decoding(let decodingError, _):
            print("resposta em formato inesperado:", decodingError)
        case .cancelled:
            break
        case .invalidURL, .encoding, .unknown:
            print(error)
        }
        return []
    }
}
```

A biblioteca não traz textos para o usuário: o app decide o que mostrar em cada caso.

## Testes

Em testes, troque a rede por um `HTTPTransport` com respostas fixas:

```swift
struct StubTransport: HTTPTransport {
    let status: Int
    let body: String

    func send(_ request: URLRequest) async throws -> TransportResponse {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}

let testClient = APIClient(
    baseURL: URL(string: "https://api.test")!,
    transport: StubTransport(status: 200, body: #"[{"id":1,"name":"Ana"}]"#)
)
let stubbedUsers = try await testClient.send(API.users)
```

## Middlewares

Autenticação, retry e log ficam em volta do transporte. O primeiro da lista é o mais externo.

```swift
struct BearerAuth: Middleware {
    let token: @Sendable () async throws -> String

    func intercept(_ request: URLRequest, next: any HTTPTransport) async throws -> TransportResponse {
        var request = request
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        return try await next.send(request)
    }
}

let authenticatedClient = APIClient(
    baseURL: URL(string: "https://api.example.com/v1")!,
    middlewares: [
        LoggingMiddleware(),              // uma linha por requisição, em os.Logger
        RetryMiddleware(maxAttempts: 3),  // repete GET/PUT/DELETE em 5xx, 429 e falhas de rede
        BearerAuth(token: { "token-atual" })
    ]
)
```

- `RetryMiddleware` não repete `POST` nem `PATCH`, e a espera entre tentativas dobra até o teto `maxDelay`.
- `LoggingMiddleware` nunca registra corpos; com `includeHeaders: true`, cabeçalhos de credencial saem como `<redacted>`.

## Concorrência

`APIClient` é um valor imutável e `Sendable`. `send` e `response(for:)` são `@concurrent`: rede e decodificação correm fora do actor de quem chama, inclusive quando a chamada parte do `MainActor`.

Em módulos com `MainActor` como isolamento padrão (o padrão dos projetos novos do Xcode 26), declare os modelos e payloads como `nonisolated`; sem isso o compilador recusa a chamada:

```swift ignore
nonisolated struct User: Codable, Sendable {
    let id: Int
    let name: String
}
```

Cancelar a `Task` que aguarda a chamada resulta em `NetworkError.cancelled`.

## Documentação

- [DOCUMENTATION.md](DOCUMENTATION.md): guia de uso e migração a partir da 3.x.
- DocC: abra o pacote no Xcode e use **Product → Build Documentation**.
- [CHANGELOG.md](CHANGELOG.md): histórico de versões.

## Migração para a 5.0

A 5.0 remove a API da linha 3.x (`NetworkManager`, `RequestConfig`, `ErrorHandler` e os tipos ligados a eles), que estava marcada como deprecated desde a 4.0. O cliente não mudou.

- **Seu código só usa `APIClient`:** troque a versão para `from: "5.0.0"`. Nada mais muda em relação à 4.1.
- **Seu código ainda usa a API da 3.x:** fique primeiro na 4.1 (`"4.1.0"..<"5.0.0"`), onde ela ainda compila com avisos, converta rota por rota com o [de-para do guia](DOCUMENTATION.md#migração-da-3x-para-a-40) e só então suba para a 5.0.

## Agentes de IA

O repositório traz um plugin do Claude Code com a skill `using-ml-network-layer`: a API da 4.x numa página, as regras de concorrência que travam o build e uma tabela de sintoma e correção. É o que um agente deve ler **antes** de abrir o código-fonte do pacote.

```text
/plugin marketplace add micheltlutz/ml-network-layer
/plugin install ml-network-layer@ml-network-layer
```

Outros agentes (Cursor, Codex e afins) podem usar o mesmo texto, que é Markdown puro: [`plugins/ml-network-layer/skills/using-ml-network-layer/SKILL.md`](plugins/ml-network-layer/skills/using-ml-network-layer/SKILL.md). Num projeto que depende do pacote, esse arquivo já está no checkout do SwiftPM, na versão que o projeto resolveu.

- [README do plugin](plugins/ml-network-layer/README.md): o que a skill faz, instalação e como trabalhar nela.
- [`docs/skill-checks.md`](docs/skill-checks.md): perguntas e tarefa usadas para testar a skill, com os resultados.

Ao mudar a API pública, atualize a skill e repita os testes.

## Publicando uma versão

1. Atualize `MLNetworkLayerVersion.current` e adicione a seção `## [X.Y.Z]` ao `CHANGELOG.md`; faça o merge em `main`.
2. Em `main`, rode `Scripts/release.sh X.Y.Z`. O script confere árvore limpa, sincronia com `origin/main`, versão e CHANGELOG, roda os testes e envia a tag anotada.
3. O workflow **Release** valida a tag de novo e publica o GitHub Release com as notas do CHANGELOG.

Os exemplos deste README e do guia são compilados no CI por `Scripts/check-doc-snippets.sh`.

## Contribuindo

Issues e pull requests são bem-vindos. Veja o [guia de contribuição](CONTRIBUTING.md), o [código de conduta](CODE_OF_CONDUCT.md) e a [política de segurança](SECURITY.md).

## Licença

MIT. Veja [LICENSE](LICENSE).

## Autor

**Michel Tlutz** · [micheltlutz.me](https://micheltlutz.me) · [@micheltlutz](https://github.com/micheltlutz)
