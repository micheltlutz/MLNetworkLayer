# Guia do MLNetworkLayer

> Versão 5.0.0 · [README](README.md) · [CHANGELOG](CHANGELOG.md)

- [Peças](#peças)
- [Rotas](#rotas)
- [Cliente](#cliente)
- [Respostas](#respostas)
- [Erros](#erros)
- [Testes](#testes)
- [Middlewares](#middlewares)
- [Concorrência](#concorrência)
- [Migração da 3.x para a 4.0](#migração-da-3x-para-a-40)

## Peças

| Tipo | Papel |
|---|---|
| `Request<Response>` | Descreve uma chamada: método, caminho, query, cabeçalhos e corpo. O tipo de resposta faz parte da rota. |
| `APIClient` | Executa as rotas contra uma `baseURL`, com cabeçalhos e codificadores configurados uma vez. |
| `NetworkError` | Tudo o que o cliente lança. |
| `HTTPTransport` | Quem de fato envia o `URLRequest`. `URLSessionTransport` em produção; um transporte fixo em testes. |
| `Middleware` | Código em volta do transporte: autenticação, retry, log. |

Uma requisição percorre: `APIClient` monta o `URLRequest` → middlewares, do primeiro ao último → transporte → validação do status → decodificação.

## Rotas

Agrupe as rotas num `enum` sem casos. Cada uma devolve um `Request` com o tipo de resposta.

```swift
struct Article: Codable, Sendable {
    let id: Int
    let title: String
    let publishedAt: Date
}

struct ArticleDraft: Encodable, Sendable {
    let title: String
}

enum Articles {
    static func list(page: Int) -> Request<[Article]> {
        .get("/articles", query: [URLQueryItem(name: "page", value: String(page))])
    }

    static func detail(id: Int) -> Request<Article> { .get("/articles/\(id)") }
    static func create(_ draft: ArticleDraft) -> Request<Article> { .post("/articles", body: draft) }
    static func rename(id: Int, to title: String) -> Request<Article> { .patch("/articles/\(id)", body: ["title": title]) }
    static func delete(id: Int) -> Request<Void> { .delete("/articles/\(id)") }
}
```

- **Caminho:** relativo à `baseURL`, sem percent-encoding. A barra inicial é opcional.
- **Query:** `[URLQueryItem]`. O `+` em valores é enviado como `%2B`.
- **Corpo:** qualquer `Encodable & Sendable`, codificado em JSON pelo encoder do cliente. `Content-Type: application/json` é definido quando há corpo.
- **Outros métodos:** `Request(.head, "/articles")`.

## Cliente

```swift
let client = APIClient(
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

- **`baseURL`:** precisa de esquema e host; pode ter prefixo de caminho (`/v1`).
- **Cabeçalhos:** `Accept: application/json` é o padrão; `defaultHeaders` o substituem, e os cabeçalhos da rota substituem os dois. Nomes não diferenciam maiúsculas.
- **Codificadores:** as fábricas rodam a cada requisição, então não há estado compartilhado entre chamadas.
- **Sessão:** o transporte padrão usa `URLSession.shared`. Para outra configuração, passe `transport: URLSessionTransport(session: suaSessão)`.

O cliente é um valor imutável: crie um por API e reutilize.

## Respostas

```swift
let articles = try await client.send(Articles.list(page: 1))        // [Article]
try await client.send(Articles.delete(id: 7))                       // sem corpo

let created = try await client.response(for: Articles.create(ArticleDraft(title: "Olá")))
print(created.statusCode, created.header("Location") ?? "", created.value.id)
```

`response(for:)` também aceita rotas `Request<Void>` (desde a 4.1.0), para ler o status ou um cabeçalho de uma resposta sem corpo:

```swift
let removal = try await client.response(for: Articles.delete(id: 7))
print(removal.statusCode, removal.header("X-Request-ID") ?? "")
```

- Qualquer status fora de 2xx lança `NetworkError.http`.
- Corpo vazio para um tipo decodificável lança `NetworkError.decoding`. Se a rota responde sem corpo, declare-a como `Request<Void>`.

## Erros

| Caso | Quando |
|---|---|
| `.http(HTTPFailure)` | O servidor respondeu com status fora de 2xx. Traz status, cabeçalhos e corpo. |
| `.transport(URLError)` | Não houve resposta: sem conexão, timeout, DNS, TLS. |
| `.decoding(DecodingError, body:)` | A resposta chegou, mas não bate com o tipo pedido. |
| `.encoding(any Error)` | O corpo da requisição não pôde ser codificado. |
| `.invalidURL(baseURL:path:)` | `baseURL` sem esquema ou host. |
| `.cancelled` | A `Task` foi cancelada. |
| `.unknown(any Error)` | Erro de um transporte ou middleware próprio. |

O app normalmente converte `NetworkError` no seu próprio erro, num lugar só:

```swift
struct ServerError: Decodable {
    let reason: String?
}

enum AppError: Error {
    case offline
    case sessionExpired
    case conflict(String)
    case server(status: Int)
    case unexpected

    init(_ error: NetworkError) {
        switch error {
        case .transport(let urlError) where urlError.code == .notConnectedToInternet:
            self = .offline
        case .http(let failure) where failure.statusCode == 401:
            self = .sessionExpired
        case .http(let failure) where failure.statusCode == 409:
            self = .conflict(failure.decode(ServerError.self)?.reason ?? "")
        case .http(let failure):
            self = .server(status: failure.statusCode)
        case .transport, .decoding, .encoding, .invalidURL, .cancelled, .unknown:
            self = .unexpected
        }
    }
}

@MainActor
func loadArticle(id: Int) async throws(AppError) -> Article {
    do {
        return try await client.send(Articles.detail(id: id))
    } catch {
        throw AppError(error)
    }
}
```

## Testes

Um transporte de teste recebe o `URLRequest` pronto, então dá para conferir o que seria enviado e devolver a resposta que o teste precisa.

```swift
struct FixedTransport: HTTPTransport {
    let status: Int
    let body: String

    func send(_ request: URLRequest) async throws -> TransportResponse {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}

let conflictClient = APIClient(
    baseURL: URL(string: "https://api.test")!,
    transport: FixedTransport(status: 409, body: #"{"reason":"Título já existe"}"#)
)

do {
    _ = try await conflictClient.send(Articles.create(ArticleDraft(title: "Olá")))
} catch {
    // AppError(error) == .conflict("Título já existe")
    print(AppError(error))
}
```

## Middlewares

Cada middleware recebe a requisição e o resto da cadeia (`next`). Pode alterar a requisição, agir sobre a resposta ou responder sem chamar `next`. A resposta chega crua: status fora de 2xx ainda não virou erro.

O primeiro da lista é o mais externo. Em `[LoggingMiddleware(), RetryMiddleware(), auth]`, o log vê uma única chamada, mesmo que o retry repita, e a autenticação roda a cada tentativa.

### `RetryMiddleware`

| | |
|---|---|
| Métodos repetidos | `GET`, `HEAD`, `PUT`, `DELETE`, `OPTIONS` |
| Status repetidos | 408, 429, 500, 502, 503, 504 |
| Falhas de rede repetidas | timeout, conexão perdida, sem internet, host inalcançável, DNS |
| Nunca repete | `POST`, `PATCH`, outros 4xx, erros permanentes de transporte, cancelamento |
| Espera | `baseDelay`, dobrando a cada tentativa, até `maxDelay` |

O cabeçalho `Retry-After` não é lido.

### `LoggingMiddleware`

Uma linha por requisição, no nível debug do `os.Logger`:

```
GET https://api.example.com/v1/articles?page=1 → 200 in 12 ms, 1024 bytes
```

Corpos nunca são registrados. Com `includeHeaders: true`, os cabeçalhos da requisição entram no log e `Authorization`, `Proxy-Authorization`, `Cookie` e `X-API-Key` saem como `<redacted>`. Para outro sistema de log, use `LoggingMiddleware { linha in ... }`.

### Um middleware próprio: renovar o token em 401

O estado mutável (o token) fica num `actor`; requisições que recebem 401 ao mesmo tempo compartilham uma única renovação.

```swift
actor TokenStore {
    private var token: String
    private var renewal: Task<String, any Error>?
    private let renew: @Sendable () async throws -> String

    init(token: String, renew: @escaping @Sendable () async throws -> String) {
        self.token = token
        self.renew = renew
    }

    func current() -> String { token }

    func renewed() async throws -> String {
        if let renewal {
            return try await renewal.value
        }
        let task = Task { try await renew() }
        renewal = task
        defer { renewal = nil }
        token = try await task.value
        return token
    }
}

struct TokenMiddleware: Middleware {
    let store: TokenStore

    func intercept(_ request: URLRequest, next: any HTTPTransport) async throws -> TransportResponse {
        var request = request
        request.setValue("Bearer \(await store.current())", forHTTPHeaderField: "Authorization")
        let first = try await next.send(request)
        guard first.response.statusCode == 401 else { return first }

        request.setValue("Bearer \(try await store.renewed())", forHTTPHeaderField: "Authorization")
        return try await next.send(request)
    }
}

let tokens = TokenStore(token: "token-inicial") { "token-renovado" }
let authenticatedClient = APIClient(
    baseURL: URL(string: "https://api.example.com/v1")!,
    middlewares: [LoggingMiddleware(), RetryMiddleware(), TokenMiddleware(store: tokens)]
)
```

## Concorrência

- `APIClient`, `Request` e os middlewares prontos são `Sendable`, sem `@unchecked`.
- `send` e `response(for:)` são `@concurrent`: rede e decodificação correm fora do actor de quem chama, mesmo com `NonisolatedNonsendingByDefault` ligado.
- Por isso o tipo de resposta precisa de uma conformidade a `Decodable` utilizável fora de qualquer actor. Em módulos com `MainActor` como isolamento padrão, declare modelos e payloads como `nonisolated struct`. Sem isso o compilador responde `main actor-isolated conformance ... cannot be used in @concurrent context`.
- Um wrapper genérico sobre `send` deve exigir `T: Decodable & Sendable`.
- `Middleware` recebe o resto da cadeia como `any HTTPTransport`, e não como closure, para que a conformidade compile igual em módulos com e sem as flags de concorrência do Swift 6.2.

## Migração da 3.x para a 4.0

A API da 3.x (`NetworkManager`, `RequestConfig`, `ErrorHandler`) ficou disponível nas versões 4.x, marcada como deprecated, e foi removida na 5.0.

### Da 4.x para a 5.0

- **Código que só usa `APIClient`:** troque a dependência para `from: "5.0.0"`. O cliente é o mesmo da 4.1.
- **Código que ainda usa a API da 3.x:** na 5.0 ele deixa de compilar (`cannot find 'NetworkManager' in scope`). Para migrar aos poucos, fixe a dependência em `"4.1.0"..<"5.0.0"`, onde a API antiga compila com avisos, siga o passo a passo abaixo e suba para a 5.0 quando os avisos acabarem.

As tabelas a seguir descrevem a passagem da 3.x para o cliente novo.

### O que deixa de compilar

| 3.x | 4.0 |
|---|---|
| `request(with:completion:)` e `receive(on:)` | removidos; use a versão `async` ou o `APIClient` |
| `NetworkManager(queue:)` | o parâmetro `queue` saiu |
| `MLNetworkLayer.VERSION.rawValue` | `MLNetworkLayerVersion.current` |
| `Data.value`, `Data.toString()`, `Data.toBase64()`, `URLComponents.setQueryItems(with:)`, `URLRequest.curlString` | deixaram de ser públicos |
| `NetworkStub`, `ResponseErrors`, `sampleData` | removidos |
| Xcode 16 / Swift 6.0 | Xcode 26+ / Swift 6.2+ |

### De-para

| 3.x | 4.0 |
|---|---|
| `NetworkManager()` | `APIClient(baseURL:)` |
| `RequestConfig(scheme:host:port:path:)` | `baseURL` no cliente, caminho na rota |
| `parameters` com `.body` | `body:` com um tipo `Encodable` |
| `parameters` com `.url` | `query: [URLQueryItem]` |
| `headers:` em cada config | `defaultHeaders` no cliente; `request.headers` na rota |
| `dateDecodeStrategy:` em cada config | `decoder:` do cliente |
| `debugMode: true` | `LoggingMiddleware()` |
| `provider: .stub` e `bundleClass` | um `HTTPTransport` de teste |
| `NetworkRouteProtocol` | `enum` com rotas que devolvem `Request` |
| `(T, ResponseHeader?)` e `.0` | `send` devolve `T` |
| `ResponseHeader` | `response(for:)` e `HTTPResponse` |
| `ResourceCreated` para 204 | `Request<Void>` |
| `ErrorHandler`, `NetworkErrors` | `NetworkError` |
| `CancellationError` | `NetworkError.cancelled` |

### Antes e depois

Uma rota e a chamada, na 3.x:

```swift ignore
enum UserAPI: NetworkRouteProtocol {
    case update(id: Int, name: String)
    case delete(id: Int)

    var config: RequestConfigProtocol {
        switch self {
        case .update(let id, let name):
            RequestConfig(host: "api.example.com", path: "/users/\(id)", method: .put,
                          encoding: .body, parameters: ["name": name], dateDecodeStrategy: .iso8601)
        case .delete(let id):
            RequestConfig(host: "api.example.com", path: "/users/\(id)", method: .delete)
        }
    }
}

let manager = NetworkManager()
do {
    let response: (User, ResponseHeader?) = try await manager.request(with: UserAPI.update(id: 1, name: "Ana").config)
    show(response.0)
    let _: (ResourceCreated, ResponseHeader?) = try await manager.request(with: UserAPI.delete(id: 1).config)
} catch is CancellationError {
    return
} catch let error as ErrorHandler {
    show(error.errorDescription ?? "", status: error.code)
}
```

Na 4.0:

```swift ignore
enum UserAPI {
    static func update(id: Int, name: String) -> Request<User> { .put("/users/\(id)", body: ["name": name]) }
    static func delete(id: Int) -> Request<Void> { .delete("/users/\(id)") }
}

let client = APIClient(baseURL: URL(string: "https://api.example.com")!, decoder: { iso8601Decoder() })
do {
    show(try await client.send(UserAPI.update(id: 1, name: "Ana")))
    try await client.send(UserAPI.delete(id: 1))
} catch {
    switch error {
    case .cancelled: return
    case .http(let failure): show(failure.decode(ServerError.self)?.reason ?? "", status: failure.statusCode)
    default: show("Algo deu errado", status: nil)
    }
}
```

### Mudanças de comportamento

- **Textos de erro:** `ErrorHandler` trazia mensagens prontas em português. `NetworkError` não traz texto; o app decide o que mostrar.
- **Corpo de erro:** antes só o formato `{message, code}` era lido. Agora o app decodifica o próprio formato com `failure.decode(_:)`.
- **Resposta sem corpo:** antes um corpo vazio era trocado por `{}`. Agora é `Request<Void>`, e corpo vazio para um tipo decodificável é erro de decodificação.
- **Cancelamento:** `NetworkError.cancelled` no cliente novo; `NetworkManager` lançava `CancellationError`.
- **Sessão:** `NetworkManager` criava uma `URLSession` com `networkServiceType = .responsiveData`. O transporte padrão usa `URLSession.shared`.
- **`Accept: application/json`** passa a ser enviado em toda requisição, salvo se você definir outro.

### Passo a passo

1. Fixe a dependência em `"4.1.0"..<"5.0.0"`. O projeto compila, com avisos de deprecated.
2. Se o módulo usa `MainActor` como isolamento padrão, marque modelos e payloads como `nonisolated struct`. Conformidades a `Codable` escritas à mão só para contornar o isolamento podem voltar a ser sintetizadas.
3. Crie o `APIClient` com a `baseURL` e o decoder que hoje se repetem em cada `RequestConfig`.
4. Converta as rotas para `Request`; troque dicionários `[String: Any]` pelos próprios payloads `Encodable`.
5. Troque o tratamento de `ErrorHandler` por um `switch` sobre `NetworkError`.
6. Nos testes, troque `.stub` ou mocks de `NetworkManagerProtocol` por um `HTTPTransport`.
7. Quando não houver mais avisos de deprecated, troque a dependência para `from: "5.0.0"`.
