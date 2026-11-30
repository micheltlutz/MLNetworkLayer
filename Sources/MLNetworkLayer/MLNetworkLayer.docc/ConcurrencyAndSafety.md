# Concorrência e segurança

Como o pacote se comporta com a concorrência estrita do Swift 6.

## ``APIClient``

``APIClient`` é um valor imutável e ``Sendable``, sem `@unchecked`: o corpo de ``Request`` é `Encodable & Sendable` e a query usa `URLQueryItem`.

Os métodos `send` e `response(for:)` são `@concurrent`: rede e decodificação correm fora do actor de quem chama, mesmo com `NonisolatedNonsendingByDefault`. Por isso o tipo de resposta precisa de uma conformidade a `Decodable` utilizável fora de qualquer actor. Em módulos com `MainActor` como isolamento padrão, declare os modelos como `nonisolated struct`; sem isso o compilador recusa a chamada.

Um wrapper genérico sobre `send` deve exigir `T: Decodable & Sendable`.

## Cancelamento

Cancelar a `Task` que aguarda `send` resulta em ``NetworkError/cancelled``, e nada é enviado se a tarefa já estava cancelada. ``RetryMiddleware`` interrompe as tentativas quando o cancelamento chega durante a espera.

## ``Middleware`` e ``HTTPTransport``

``Middleware`` recebe o resto da cadeia como `any HTTPTransport`, e não como closure. O tipo de uma closure `async` tem isolamento diferente conforme o módulo liga ou não `NonisolatedNonsendingByDefault`; com o transporte, a conformidade compila igual nos dois casos.

Estado mutável de um middleware, como um token que se renova, pertence a um `actor`.

Não há `@unchecked Sendable` no pacote.
