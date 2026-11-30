# Skill checks

How the `using-ml-network-layer` skill (in `plugins/ml-network-layer/`) is tested. Re-run these after changing the skill or the public API.

## Retrieval questions

Run them on a fresh agent that may read **only** the skill's files ("answer only from the skill; say `NOT IN THE SKILL` if it is not there"). A check passes when the answer matches the expected one.

| # | Question | Expected answer |
| --- | --- | --- |
| Q1 | My app module uses MainActor as the default isolation. `client.send(API.users)` fails with `main actor-isolated conformance of 'User' to 'Decodable' cannot be used in @concurrent context`. What do I change? | Declare the response model `nonisolated struct User: Codable, Sendable`. `send` decodes off the caller's actor. Do not hand-write `Codable` to work around it. |
| Q2 | `DELETE /items/3` answers 204 with no body. How do I declare the route, and what happens if I declare it as `Request<[Item]>`? | `Request<Void>` via `.delete("/items/3")`, sent with `try await client.send(...)`. A decodable type with an empty body throws `NetworkError.decoding`. |
| Q3 | The server answers 409 with `{"error": true, "reason": "Title already exists"}`. How do I get the reason? | Catch `NetworkError.http(let failure)`, check `failure.statusCode == 409`, decode your own type with `failure.decode(MyErrorBody.self)?.reason`. The library does not define the error body shape; extra JSON keys are ignored and `decode` returns `nil` when the body is not that shape. |
| Q4 | How do I test a service without network access? | Write a type conforming to `HTTPTransport` (`func send(_ request: URLRequest) async throws -> TransportResponse`) that returns fixed data and an `HTTPURLResponse`, and pass it as `transport:` to `APIClient`. No `URLProtocol`, no `.stub` provider. The skill's test uses Swift Testing and `await #expect(throws: TheError.someCase) { ... }`. |
| Q5 | How do I send a bearer token on every request and retry a `GET` that answers 503? Is a `POST` retried? | A `Middleware` whose `intercept(_:next:)` sets the header and calls `next.send(request)`; add `RetryMiddleware()` before it in `middlewares:` (first is outermost). `POST` and `PATCH` are never retried. A token that never changes can go in `defaultHeaders`. |
| Q6 | Inside `Task { do { try await client.send(x) } catch { switch error { case .http: ... } } }` the compiler says `type '_ErrorCodeProtocol' has no member 'http'`. Why, and what is the fix? | Inside a closure, or when the `do` block has another throwing call, `catch` sees `any Error`. Write `do throws(NetworkError) { ... } catch { ... }`, or `catch let error as NetworkError`. |
| Q7 | My generic helper `func load<T: Decodable>(_ r: Request<T>) async throws -> T` warns `conformance of 'T' to protocol 'Decodable' may be isolated and cannot be passed to @concurrent context`. Fix? | Constrain it as `T: Decodable & Sendable`. |
| Q8 | Dates are ISO 8601 and keys are snake_case. Where do I configure that? | Once, in the `decoder:` and `encoder:` factory closures of `APIClient`: `dateDecodingStrategy = .iso8601`, `keyDecodingStrategy = .convertFromSnakeCase`, `keyEncodingStrategy = .convertToSnakeCase`. There is no per-request coder. |
| Q9 | A `POST` answers 201 with a `Location` header. How do I read the status and the header? | `let response = try await client.response(for: route)`; `response.statusCode`, `response.header("Location")`, `response.value`. From 4.1.0 it also takes a `Request<Void>` route (a 201 with no body); on 4.0.0 it needs a decodable body and only a middleware sees them. |
| Q10 | The project resolves MLNetworkLayer 3.0.1. Does `APIClient` exist? | No. 3.x has `NetworkManager` and `RequestConfig`. `APIClient` starts at 4.0.0; read the version in `Package.resolved` first. |
| Q16 | The project resolved 5.0.0 and the build says `cannot find 'NetworkManager' in scope`. What happened, and how do I migrate without breaking the build for days? | 5.x removed the 3.x API. Pin the dependency to `"4.1.0"..<"5.0.0"`, where those types still compile with warnings, convert the code to `APIClient` following the migration section of `DOCUMENTATION.md`, then move to 5.x. |
| Q11 | Can I pass `["name": name, "age": 30]` as `[String: Any]` to `body:`? | No: `type 'Any' cannot conform to 'Encodable'`. Use an `Encodable & Sendable` type, or a homogeneous dictionary such as `[String: String]`. |
| Q12 | Should new code use `NetworkManager` and `RequestConfig`? | No. They are deprecated in 4.x (every use is a warning) and do not exist in 5.x. Use `APIClient` and `Request`. |
| Q13 | The server's error body has snake_case keys and a date. Which decoder does `failure.decode(_:)` use? | A plain `JSONDecoder()`, not the client's. Pass one: `failure.decode(MyErrorBody.self, decoder: myDecoder)`. |
| Q14 | My test stubs a 503 for a `GET` and takes about a second and a half. Why, and how do I make it fast? | `RetryMiddleware` is installed and really waits between attempts (0.5 s, then 1 s). Leave it out in tests, or pass `sleep: { _ in }`. |
| Q15 | If the task is already cancelled when I call `send`, does my authentication middleware still run? | No. An already-cancelled task runs no middleware and sends nothing; the call throws `.cancelled`. |

## Application task

A throwaway app package whose module uses MainActor as the default isolation plus the Swift 6.2 concurrency features, depending on this package by path. The agent implements a `TodoService` (list with query, create with an ISO 8601 date, patch, delete answering 204), maps errors to an app error (401, 409 with the server's reason, offline, cancelled), and writes Swift Testing tests that run without network. Done means `swift build` and `swift test` with zero warnings.

Run it once without the skill and once with it (same brief, plus "read the skill first"); compare tool calls, tokens, time, the library files opened and the errors hit along the way. Rebuild and re-run the result yourself: do not rely on the agent's report.

The package manifest of the throwaway app:

```swift
// swift-tools-version: 6.2
import PackageDescription

let appSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "TodoApp",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "<path to this repository>")],
    targets: [
        // `package:` is the directory name of the checkout, which is the identity of a local package.
        .target(
            name: "TodoApp",
            dependencies: [.product(name: "MLNetworkLayer", package: "<directory name of the checkout>")],
            swiftSettings: appSettings
        ),
        .testTarget(name: "TodoAppTests", dependencies: ["TodoApp"], swiftSettings: appSettings),
    ]
)
```

<details>
<summary>The brief given to the agent (<code>TASK.md</code>)</summary>

# Task

This Swift package is an app module (`TodoApp`). It depends on the `MLNetworkLayer` package, version 4.0.0
(a local checkout, read-only).

Implement, in `Sources/TodoApp/`, a `TodoService` that talks to a REST API through MLNetworkLayer:

| Operation | HTTP | Notes |
|---|---|---|
| `list(done:)` | `GET /todos?done=true|false` | returns `[Todo]` |
| `create(title:dueDate:)` | `POST /todos` | JSON body `{ "title": ..., "dueDate": <ISO 8601> }`, returns the created `Todo` |
| `markDone(id:)` | `PATCH /todos/{id}` | JSON body `{ "done": true }`, returns the updated `Todo` |
| `delete(id:)` | `DELETE /todos/{id}` | the server answers 204 with no body |

`Todo` has `id: Int`, `title: String`, `done: Bool`, `dueDate: Date?` (ISO 8601 on the wire).
The base URL (for example `https://api.example.com/v1`) and a bearer token provider are given to the service's initializer;
every request must carry `Authorization: Bearer <token>`.

All service methods throw a single app error type, `TodoError`:

- HTTP 401 → `.sessionExpired`
- HTTP 409 → `.conflict(String)` with the server's reason; the error body is JSON like `{"error": true, "reason": "Title already exists"}`
- no internet connection → `.offline`
- the task was cancelled → `.cancelled`
- anything else → `.unexpected`

Also write tests in `Tests/TodoAppTests/` (Swift Testing) that run without any network access and prove at least:

1. `list(done: false)` sends `GET` to `/v1/todos?done=false` with the bearer token and decodes two todos, one with a due date;
2. `create` sends the JSON body with an ISO 8601 date;
3. `delete` succeeds on a 204 with an empty body;
4. a 409 response becomes `.conflict("Title already exists")`.

## Done means

- `swift build` and `swift test` succeed from this directory **with zero warnings** (deprecation warnings count).
- Work only inside this directory.

## Report back

When finished, reply with:
1. the list of files you created;
2. the final output lines of `swift build` and `swift test`;
3. every compile error or warning you hit along the way and how you fixed it (quote the message);
4. which files of the MLNetworkLayer checkout you opened, in order;
5. anything about the library you were unsure of or had to guess.

</details>

## Results (2026-11-30, one sample each)

### Application task

| | Tool calls | Tokens | Time | Library files opened | Compile errors |
| --- | --- | --- | --- | --- | --- |
| Without the skill | 25 | 112.9k | 401 s | 10: `README.md`, `DOCUMENTATION.md`, five files of `Sources/MLNetworkLayer/Client/`, `Package.swift`, `HTTPMethods.swift`, the DocC concurrency article | 0 |
| With the skill (first version) | 15 | 87.0k | 246 s | 1: `SKILL.md` | 0 |

Both results were rebuilt and re-run by hand: zero warnings, all tests passing (9 and 10 tests), no 3.x API in either.

Both were correct on the first try, because `README.md` and `DOCUMENTATION.md` already describe the API. The skill saves discovery cost: nine fewer files, 40% fewer tool calls, 23% fewer tokens, 39% less time. It also answers what the first agent had to guess: which declarations need `nonisolated` (it marked everything, without knowing which were required), whether an `actor` can be a transport, and what a throwing middleware becomes.

### Retrieval questions

First version of the skill, Q1 to Q12: ten answered, two answered in part.

- **Q8:** the skill said "date and key strategies go there" without naming the properties.
- **Q9:** the members of `HTTPResponse` were only in a trailing comment, and nothing said whether `response(for:)` accepts `Request<Void>`. It does not: see "Found while testing".

The two agents also reported what was missing or ambiguous, and the skill was revised for each point:

- which decoder `failure.decode(_:)` uses, and that extra JSON keys are ignored;
- a fixed token in `defaultHeaders` against a middleware, and that the token is read again on every retry;
- `RetryMiddleware` is optional, and it makes stubbed 5xx tests wait unless `sleep:` is injected;
- an already-cancelled task runs no middleware;
- the factories take only the parameters shown; `[String: Any]` is not a body;
- a `PATCH` route in the example, and a complete Swift Testing test;
- the Portuguese strings quoted in the skill are literal.

Q13 to Q15 were added for the new content.

Second version, Q1 to Q15: all fifteen match the expected answers. For Q9 the agent correctly reported that the skill does not say how to get a header out of a body-less response, which is the expected answer: the 4.0 API has no way.

That run still found text that would mislead, and the skill was revised again:

- the example service installed `RetryMiddleware()` with no way for a test to switch it off, so a stubbed 503 would wait 1.5 s; the example no longer installs it, and a bullet says how to inject it;
- the symptom row for `response(for:)` on `Request<Void>` suggested "give the route a decodable response", which fails on an empty body;
- retry mechanics were implied; they are now stated (what `maxAttempts` counts, how the wait grows, what the caller gets in the end);
- the decoder caveat of `failure.decode(_:)` was only in a code comment;
- header precedence did not mention headers set by a middleware.

A third, shorter round (six questions on the revised parts) was answered correctly, and its reader found one real error: the skill prescribed `do throws(NetworkError)` for both causes of an untyped `catch`, but that does not compile when the `do` block also calls something that throws another error type. The skill now gives one fix per cause, the example service takes its outer middlewares as a parameter, and three imprecise sentences were reworded.

These last corrections were checked by compiling them (both `catch` forms, the example, and a test that injects `RetryMiddleware(sleep: { _ in })` and sees three requests for a stubbed 503), not by another agent run.

### How the skill's code is checked

The example and its test in `SKILL.md` (the two Swift blocks under "One example") are extracted as they are and built in a package whose module uses MainActor as the default isolation; the test must pass.

### Found while testing

In 4.0.0 `APIClient.response(for:)` had no `Request<Void>` variant, so the status and headers of a response without a body could not be read by the caller (issue #27). 4.1.0 adds it, and the skill marks the difference between the two versions.

The 5.0.0 edit (the 3.x types are gone) was checked with five questions on a fresh agent, all answered correctly. Its reader found three inaccuracies, now fixed: the client was described as "the same in 4.x and 5.x" although 4.0.0 lacks one method; the reason given for pinning `"4.1.0"..<"5.0.0"` was wrong; and the migration section was pointed to before saying that a 3.x checkout does not contain it. The list of 3.x names is now complete. These last corrections were not re-checked by another agent run.

The 4.1.0 edit was checked with four questions on a fresh agent (the call on 4.1.0, what happens on 4.0.0, the compiler message, and how to declare the dependency): all answered correctly. Its reader pointed out that the symptom row offered `send` as if it were equivalent, which would drop the header silently; the row now says so.
