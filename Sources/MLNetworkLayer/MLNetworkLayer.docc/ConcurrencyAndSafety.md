# Concorrência e segurança

## ``APIClient``

``APIClient`` é um valor imutável e ``Sendable``, sem `@unchecked`: o corpo de ``Request`` é `Encodable & Sendable` e a query usa `URLQueryItem`.

Os métodos `send` e `response(for:)` são `@concurrent`: rede e decodificação correm fora do actor de quem chama, mesmo com `NonisolatedNonsendingByDefault`. Por isso o tipo de resposta precisa de uma conformidade a `Decodable` utilizável fora de qualquer actor. Em módulos com `MainActor` como isolamento padrão, declare os modelos como `nonisolated struct`; sem isso o compilador recusa a chamada.

Cancelar a `Task` resulta em ``NetworkError/cancelled``.

## ``NetworkManager`` e `Sendable`

``NetworkManager`` é uma classe `final` marcada como ``Sendable``. Ela não compartilha um ``JSONDecoder`` mutável entre requisições: cada decodificação cria um decoder configurado com a estratégia de data da configuração, o que torna o uso concorrente no mesmo manager seguro para a parte de JSON.

## Cancelamento

No caminho **rede** (``NetworkProviderType/network``), a chamada usa ``URLSession/data(for:)``. Quando a `Task` do chamador é cancelada, a requisição é cancelada e a chamada lança `CancellationError` (não ``ErrorHandler``), para que o cancelamento não chegue ao app como erro apresentável.

## Tipos de resposta `T` e `H`

As APIs de ``NetworkManager`` exigem `T: Decodable & Sendable` e `H: Decodable & Sendable` para alinhar com a verificação estrita de concorrência do Swift 6. Modelos de resposta tipados como `struct` geralmente satisfazem isso automaticamente.

## ``RequestConfig`` e `@unchecked Sendable`

``RequestConfig`` adota ``Sendable`` via `@unchecked` porque contém `[String: Any]` e `AnyClass?`, que o compilador não considera `Sendable`. **Contrato recomendado:** não mutar `parameters`, `provider`, `bundleClass` ou outros campos enquanto a mesma instância estiver sendo usada por uma requisição em andamento; para novas requisições ou threads, prefira cópias independentes.

## Stubs (`.stub`)

O carregamento de JSON local para stub usa I/O e decodificação no executor da chamada `async` (sem fila extra), mantendo o mesmo modelo de um ``JSONDecoder`` por operação.
