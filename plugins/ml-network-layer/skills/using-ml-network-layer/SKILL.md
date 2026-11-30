---
name: using-ml-network-layer
description: Use when a Swift project depends on MLNetworkLayer (ml-network-layer in Package.swift, Package.resolved or an Xcode package reference), or when writing, fixing or testing code that uses APIClient, Request, NetworkError, HTTPTransport, Middleware, RetryMiddleware, LoggingMiddleware, NetworkManager or RequestConfig. Also when a build says "main actor-isolated conformance ... cannot be used in @concurrent context" or "type '_ErrorCodeProtocol' has no member 'http'".
---

# Using MLNetworkLayer

Routes are values (`Request<Response>`), one `APIClient` sends them, and every failure is a `NetworkError`. This page lists the whole public API of the client, which is the same from 4.1.0 through 5.x (4.0.0 lacks one method, marked where it appears): read it **instead of** the package source. The 3.x types are named below but not documented here.

## First: which version?

`grep -i -E -A8 'network-?layer' Package.resolved` (Xcode: `*.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`).

- **5.x:** this page. The 3.x types do not exist.
- **4.x:** this page. The 3.x types still compile, but every use is a deprecation warning. Where 4.0.0 and 4.1.0 differ, the line says so.
- **3.x:** `APIClient` does not exist. The API there is `NetworkManager` with `RequestConfig`, and errors arrive as `ErrorHandler`.

The 3.x types are: `NetworkManager`, `NetworkManagerProtocol`, `RequestConfig`, `RequestConfigProtocol`, `NetworkRouteProtocol`, `ParameterEncoding`, `NetworkProviderType`, `ErrorHandler`, `NetworkErrors`, `NetworkErrorsProtocol`, `DefaultError`, `ResponseHeader`, `ResourceCreated`.

Write new code with `APIClient`. To move existing code off the 3.x types:

1. pin the dependency to `"4.1.0"..<"5.0.0"` and resolve: in that range the 3.x types and the complete client coexist;
2. follow the section "Migração da 3.x para a 4.0" of `DOCUMENTATION.md` in that checkout (a 3.x checkout does not have the section; 4.x and 5.x do);
3. when no deprecation warning is left, move to `from: "5.0.0"`.

The package's documentation and deprecation messages are in Portuguese; Portuguese text quoted on this page is literal.

**Declaring the dependency.** The repository is `ml-network-layer`; the product and the module are `MLNetworkLayer`. In a `Package.swift` name both:

```swift
.package(url: "https://github.com/micheltlutz/ml-network-layer.git", from: "5.0.0")
// in the target:
.product(name: "MLNetworkLayer", package: "ml-network-layer")
```

`package:` is the last component of the URL without `.git` (or of the path, for a local checkout). `import MLNetworkLayer` does not change.

## The whole API (4.x and 5.x)

Signatures to read, not code to paste.

```swift
import MLNetworkLayer

// Routes. `Response` is a marker: Void for "no body".
Request<Response>(_ method: HTTPMethod, _ path: String, query: [URLQueryItem] = [],
                  headers: [String: String] = [:], body: (any Encodable & Sendable)? = nil)
// Factories take exactly these parameters and nothing else; `query:` and `body:` may be left out (`.post("/items")`):
.get(path, query: [])   .post(path, body: nil)   .put(path, body: nil)   .patch(path, body: nil)   .delete(path)
// For anything else (headers, query on a POST, HEAD) use the initializer or set the vars:
//   var r = Request<T>.post("/x", body: payload); r.query = [...]; r.headers["X-Trace"] = id
// vars: method, path, query, headers, body.   HTTPMethod: get post put patch delete head options connect trace
// body: a struct, or a dictionary with one value type such as [String: String]. Mixed value types need a struct.
// Never [String: Any].

// Client: an immutable Sendable value. Create one per API and reuse it.
APIClient(baseURL: URL, transport: any HTTPTransport = URLSessionTransport(), middlewares: [any Middleware] = [],
          defaultHeaders: [String: String] = [:],
          decoder: @Sendable () -> JSONDecoder = { JSONDecoder() }, encoder: @Sendable () -> JSONEncoder = { JSONEncoder() })
client.send(_: Request<T>) async throws(NetworkError) -> T                         // T: Decodable
client.send(_: Request<Void>) async throws(NetworkError)                           // 204, or body ignored
client.response(for: Request<T>) async throws(NetworkError) -> HTTPResponse<T>     // T: Decodable
client.response(for: Request<Void>) async throws(NetworkError) -> HTTPResponse<Void>   // from 4.1.0; 4.0.0 does not have it
HTTPResponse<T>: .value: T   .statusCode: Int   .header(_ name: String) -> String?   .urlResponse: HTTPURLResponse

enum NetworkError: Error, Sendable {
    case invalidURL(baseURL: URL, path: String)   // baseURL has no scheme or host
    case encoding(any Error)                      // request body could not be encoded
    case transport(URLError)                      // no response: offline, timeout, DNS, TLS
    case http(HTTPFailure)                        // status outside 2xx
    case decoding(DecodingError, body: Data)      // response does not match T
    case cancelled
    case unknown(any Error)                       // thrown by your own transport or middleware
    var statusCode: Int?                          // only for .http
}
HTTPFailure: .statusCode: Int   .header(_ name: String) -> String?   .body: Data   .urlResponse: HTTPURLResponse
             .decode(MyErrorBody.self, decoder: JSONDecoder = JSONDecoder()) -> MyErrorBody?
             // nil when the body is not that shape; extra JSON keys are ignored. It uses a plain JSONDecoder, not the
             // client's: pass `decoder:` when the error body has dates or snake_case keys.

typealias TransportResponse = (data: Data, response: HTTPURLResponse)
protocol HTTPTransport: Sendable { func send(_ request: URLRequest) async throws -> TransportResponse }
URLSessionTransport(session: URLSession = .shared)
protocol Middleware: Sendable {
    func intercept(_ request: URLRequest, next: any HTTPTransport) async throws -> TransportResponse
}
RetryMiddleware(maxAttempts: Int = 3, baseDelay: TimeInterval = 0.5, maxDelay: TimeInterval = 30, sleep: (@Sendable (TimeInterval) async throws -> Void)? = nil)
LoggingMiddleware(logger: Logger = Logger(subsystem: "MLNetworkLayer", category: "HTTP"), includeHeaders: Bool = false)
LoggingMiddleware(includeHeaders: Bool = false, log: @Sendable (String) -> Void)
MLNetworkLayerVersion.current   // the resolved version as a string, such as "5.0.0"
```

## Behaviour to rely on

- **URL:** `baseURL` (may end in a prefix such as `/v1`) plus the route path. The leading slash is optional. Pass the path unencoded, with path parameters interpolated (`"/todos/\(id)"`). Query parameters go in `query:`, never after a `?` in the path. A `+` in a query value is sent as `%2B`.
- **Headers:** `Accept: application/json` always, `Content-Type: application/json` when there is a body. `defaultHeaders` replace those, `request.headers` replace both, and a header set by a middleware replaces all of them. Names are case-insensitive.
- **Status:** anything outside 2xx throws `.http`. The library defines no error-body shape and no user-facing text: decode your server's body with `failure.decode(_:)`. That call uses a plain `JSONDecoder`, not the client's; pass `decoder:` if the error body needs strategies.
- **Empty body:** fine for `Request<Void>`; for a decodable `T` it throws `.decoding`. A route that answers 204 is `Request<Void>`.
- **Status and headers of a success:** `response(for:)`. From 4.1.0 it also takes `Request<Void>`, for a response with no body (the `Location` of a 201); the body, if any, is ignored. On 4.0.0 it needs a decodable body, and for `Request<Void>` only a middleware sees them.
- **Coders:** the `decoder:` and `encoder:` closures run on every request, and there is no per-request coder. Strategies go there: `decoder.dateDecodingStrategy = .iso8601`, `decoder.keyDecodingStrategy = .convertFromSnakeCase`, `encoder.dateEncodingStrategy = .iso8601`, `encoder.keyEncodingStrategy = .convertToSnakeCase`.
- **Authentication:** a token that never changes can go in `defaultHeaders: ["Authorization": "Bearer ..."]`. A token that can change needs a middleware (see the example). With `[RetryMiddleware(), BearerAuth(...)]` the token is read again on every attempt.
- **Cancellation:** cancelling the task makes the call throw `NetworkError.cancelled`. A task that is already cancelled runs no middleware and sends nothing.
- **Errors from your transport or middleware:** `CancellationError` and `URLError(.cancelled)` become `.cancelled`; any other `URLError` becomes `.transport`; anything else becomes `.unknown`.
- **Middlewares:** the first in the array is the outermost. They receive the raw response, so a 401 or 503 is not an error yet and can be retried.
- **`RetryMiddleware`** repeats `GET HEAD PUT DELETE OPTIONS` on 408, 429, 500, 502, 503, 504 and on timeout, connection lost, no internet, host or DNS failure. It never repeats `POST` or `PATCH`, and it ignores `Retry-After`. `maxAttempts` counts the first try; the wait starts at `baseDelay` and doubles up to `maxDelay`, with no jitter. When the attempts run out, the last response or error continues as usual (a 503 becomes `.http`).
- **Retry in tests:** `RetryMiddleware` is optional: add it as the first element of `middlewares:` when you want it. While it is installed, a stubbed 500, 502, 503, 504, 408, 429 or timeout on a `GET` really waits (0.5 s, then 1 s). Let the service take its outer middlewares as a parameter, as the example does: production passes `[RetryMiddleware()]`, tests pass nothing or `[RetryMiddleware(sleep: { _ in })]`.
- **Test targets** need `import MLNetworkLayer` for `HTTPTransport` and `TransportResponse`. SwiftPM accepts the import through the app target's dependency; if an Xcode test target cannot find the module, add the package product to that target.
- **`LoggingMiddleware`** writes one line per request (`GET https://… → 200 in 12 ms, 1024 bytes`) and never logs bodies.

## Concurrency rules

`send` and `response(for:)` are `@concurrent`: the request and the decoding run off the caller's actor, also when called from the main actor.

In a module where MainActor is the default isolation (new Xcode 26 projects):

| Declaration | `nonisolated` |
| --- | --- |
| Response models, the `T` of `Request<T>` | **Required.** Without it the call does not compile. Write `nonisolated struct Todo: Codable, Sendable`; do not hand-write `Codable` to get around it. |
| Payloads, the routes `enum`, the service, the app error, transports, middlewares | Compiles with or without it. Mark them `nonisolated` anyway, so they can be used off the main actor. |

- A transport can be a `struct`, a `final class` or an `actor`. An `actor` is the simplest test double that records requests.
- A generic wrapper over `send` must be constrained `T: Decodable & Sendable`.
- Mutable state in a middleware (a token that is refreshed) belongs in an `actor`.
- **Typed `catch`.** In a plain `do { try await client.send(x) } catch { }` the `error` is already `NetworkError` and a `switch` over it is exhaustive. That stops being true in two cases, each with its own fix:
  - inside a closure (`Task { }`, a SwiftUI `.task { }`): write `do throws(NetworkError) { ... } catch { ... }`;
  - when the `do` block also has a call that throws another error type: write `catch let error as NetworkError { ... } catch { ... }`, or give that call its own `do`.

## One example

```swift
import Foundation
import MLNetworkLayer

nonisolated struct Todo: Codable, Sendable, Equatable { let id: Int; let title: String; let dueDate: Date? }
nonisolated struct NewTodo: Encodable, Sendable { let title: String; let dueDate: Date? }
nonisolated struct ServerError: Decodable { let reason: String? }   // your server's shape, not the library's

nonisolated enum Todos {
    static func list(done: Bool) -> Request<[Todo]> { .get("/todos", query: [URLQueryItem(name: "done", value: String(done))]) }
    static func create(_ todo: NewTodo) -> Request<Todo> { .post("/todos", body: todo) }
    static func rename(id: Int, to title: String) -> Request<Todo> { .patch("/todos/\(id)", body: ["title": title]) }
    static func delete(id: Int) -> Request<Void> { .delete("/todos/\(id)") }
}

nonisolated enum TodoError: Error, Equatable {
    case sessionExpired, conflict(String), offline, cancelled, unexpected

    init(_ error: NetworkError) {
        switch error {
        case .http(let failure) where failure.statusCode == 401: self = .sessionExpired
        case .http(let failure) where failure.statusCode == 409: self = .conflict(failure.decode(ServerError.self)?.reason ?? "")
        case .transport(let urlError) where urlError.code == .notConnectedToInternet: self = .offline
        case .cancelled: self = .cancelled
        case .http, .transport, .decoding, .encoding, .invalidURL, .unknown: self = .unexpected
        }
    }
}

nonisolated struct BearerAuth: Middleware {
    let token: @Sendable () async throws -> String
    func intercept(_ request: URLRequest, next: any HTTPTransport) async throws -> TransportResponse {
        var request = request
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        return try await next.send(request)
    }
}

nonisolated struct TodoService: Sendable {
    private let client: APIClient

    /// `outer` runs outside the authentication: production passes `[RetryMiddleware()]`, tests leave it empty.
    init(baseURL: URL, token: @escaping @Sendable () async throws -> String,
         outer: [any Middleware] = [], transport: any HTTPTransport = URLSessionTransport()) {
        client = APIClient(
            baseURL: baseURL, transport: transport, middlewares: outer + [BearerAuth(token: token)],
            decoder: { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d },
            encoder: { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e })
    }

    func list(done: Bool) async throws(TodoError) -> [Todo] {
        do { return try await client.send(Todos.list(done: done)) } catch { throw TodoError(error) }
    }

    func delete(id: Int) async throws(TodoError) {
        do { try await client.send(Todos.delete(id: id)) } catch { throw TodoError(error) }
    }
}

// Test double: no network, no URLProtocol. Pass it as `transport:` and assert on `requests`.
actor StubTransport: HTTPTransport {
    private(set) var requests: [URLRequest] = []
    let status: Int, body: String
    init(status: Int, body: String = "") { self.status = status; self.body = body }

    func send(_ request: URLRequest) async throws -> TransportResponse {
        requests.append(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
```

A test of it, with Swift Testing (the file imports `Foundation`, `MLNetworkLayer`, `Testing` and `@testable import` of the app module):

```swift
@Test func conflictCarriesTheServerReason() async throws {
    let stub = StubTransport(status: 409, body: #"{"error":true,"reason":"Title already exists"}"#)
    let service = TodoService(baseURL: URL(string: "https://api.example.com/v1")!, token: { "t0k3n" }, transport: stub)

    await #expect(throws: TodoError.conflict("Title already exists")) {
        try await service.list(done: false)
    }

    let sent = try #require(await stub.requests.first)
    #expect(sent.httpMethod == "GET")
    #expect(sent.url?.absoluteString == "https://api.example.com/v1/todos?done=false")
    #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer t0k3n")
}
```

For a request body, assert on `sent.httpBody`; set `encoder.outputFormatting = [.sortedKeys]` when comparing JSON text.

## Symptom to fix

| Symptom | Fix |
| --- | --- |
| `main actor-isolated conformance of 'X' to 'Decodable' cannot be used in @concurrent context` | `nonisolated struct X: Codable, Sendable` |
| `type '_ErrorCodeProtocol' has no member 'http'` in a `catch` | The `catch` is untyped. In a closure: `do throws(NetworkError) { ... } catch { ... }`. With another throwing call in the same `do`: `catch let error as NetworkError { ... } catch { ... }` |
| `conformance of 'T' to protocol 'Decodable' may be isolated and cannot be passed to @concurrent context` | Constrain the generic: `T: Decodable & Sendable` |
| `type 'Any' cannot conform to 'Encodable'` | `body:` takes `Encodable & Sendable`: a struct, or a dictionary with one value type such as `[String: String]` |
| `type 'Void' cannot conform to 'Decodable'` on `response(for:)` | The project resolved 4.0.0, where `response(for:)` needs a decodable body. It takes `Request<Void>` from 4.1.0: update the package. Replacing the call with `send` compiles but returns nothing, so the status and headers are lost |
| `cannot specialize non-generic type 'Request'` | The app has its own `Request`: write `MLNetworkLayer.Request<T>` |
| `product 'MLNetworkLayer' required by package '...' target '...' not found` | The dependency was written as the plain string `"MLNetworkLayer"`: use `.product(name: "MLNetworkLayer", package: "ml-network-layer")` |
| `cannot find 'APIClient' in scope` | The project resolved 3.x, or the target lacks the `MLNetworkLayer` product or the import |
| `'NetworkManager' is deprecated: Use APIClient e Request<Response>` (the same for the other 3.x names, each naming its replacement) | 3.x API in 4.x: move the call to `APIClient` |
| `cannot find 'NetworkManager' in scope` or `cannot find type 'RequestConfigProtocol' in scope`, with any of the 3.x names | The project resolved 5.x, where the 3.x API is gone. Follow the three steps under "First: which version?" |
| `.decoding` on a 204 or an empty body | Declare the route as `Request<Void>` |
| `.invalidURL` | `baseURL` has no scheme or host (`"api.example.com/v1"`) |
| A `POST` is not retried | By design; retry it yourself if the endpoint is idempotent |

## Verify before saying done

Build with zero warnings (a deprecation warning means 3.x API slipped in) and run a test that goes through a stub `HTTPTransport`, asserting both the recorded `URLRequest` and the decoded value or the mapped error.

## Read next

Only if this page did not answer it. In the package checkout (`.build/checkouts/<repository>/`, or `<DerivedData>/<project>/SourcePackages/checkouts/<repository>/` in Xcode):

- `DOCUMENTATION.md`: guide, token-refresh middleware with an `actor`, and the migration tables from 3.x.
- `Sources/MLNetworkLayer/Client/`: the files behind this page.
