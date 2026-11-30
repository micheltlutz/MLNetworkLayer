# Changelog

> **Projeto:** MLNetworkLayer  
> **Autor:** Michel Tlutz ([@micheltlutz](https://github.com/micheltlutz))  
> **Website:** [micheltlutz.me](https://micheltlutz.me)

Todas as mudanças notáveis neste projeto serão documentadas neste arquivo.

O formato é baseado em [Keep a Changelog](https://keepachangelog.com/pt-BR/1.0.0/),
e este projeto adere ao [Semantic Versioning](https://semver.org/lang/pt-BR/).

## [5.0.0] - 2026-11-30

O pacote passa a conter só o cliente novo. Quem usa apenas `APIClient` troca a versão da dependência e nada mais; o passo a passo para quem ainda usa a API da 3.x está em [DOCUMENTATION.md](DOCUMENTATION.md#migração-da-3x-para-a-40).

### Removido
- **Breaking:** a API da linha 3.x, deprecated desde a 4.0: `NetworkManager`, `NetworkManagerProtocol`, `RequestConfig`, `RequestConfigProtocol`, `NetworkRouteProtocol`, `ParameterEncoding`, `NetworkProviderType`, `ErrorHandler`, `NetworkErrors`, `NetworkErrorsProtocol`, `DefaultError`, `ResponseHeader` e `ResourceCreated` (#22).
- Com ela saem o último `@unchecked Sendable` do pacote, o `print` do modo debug e as mensagens de erro em português fixas na biblioteca (#22).

### Alterado
- Nenhuma mudança no cliente: `APIClient`, `Request`, `NetworkError`, transportes e middlewares têm a mesma API da 4.1.0.

## [4.1.0] - 2026-11-30

### Adicionado
- `APIClient.response(for:)` aceita `Request<Void>` e devolve `HTTPResponse<Void>`: dá para ler o status e os cabeçalhos de uma resposta sem corpo, como o `Location` de um 201 (#27).
- Plugin do Claude Code com a skill `using-ml-network-layer`, em `plugins/ml-network-layer/`: a API da 4.x numa página, regras de concorrência e tabela de sintoma e correção para agentes de IA. Os testes da skill estão em `docs/skill-checks.md`.
- Ícone do projeto (`plugins/ml-network-layer/icon.svg` e `icon.png`).

### Corrigido
- `Scripts/check-doc-snippets.sh` falhava quando o diretório do repositório não tinha o nome do produto, como passou a acontecer no CI depois da troca de nome.

### Alterado
- O repositório passa a se chamar `ml-network-layer`. Pacote, produto e módulo continuam `MLNetworkLayer`; a URL antiga segue redirecionando. Em `Package.swift`, o argumento `package:` de `.product(name:package:)` passa a ser `"ml-network-layer"` (#25).

## [4.0.0] - 2026-11-30

API nova, com rotas e erros tipados. A API da linha 3.x continua disponível, marcada como deprecated; o guia de migração está em [DOCUMENTATION.md](DOCUMENTATION.md#migração-da-3x-para-a-40).

### Adicionado
- `APIClient` e `Request<Response>`: a rota carrega o tipo de resposta, o corpo é `Encodable` e `Request<Void>` cobre respostas sem corpo (#11).
- `NetworkError`: erro único e tipado (`throws(NetworkError)`), que preserva o corpo da resposta de erro e o `DecodingError` (#12).
- `HTTPTransport` e `URLSessionTransport`: transporte injetável, para testar sem rede (#13).
- `HTTPResponse` e `HTTPFailure`: acesso a status e cabeçalhos da resposta.
- `Middleware`: cadeia em volta do transporte, para autenticação, retry e log sem tocar nas rotas (#14).
- `RetryMiddleware`: repete requisições idempotentes em falhas transitórias, com espera exponencial, limitada por `maxDelay`, e cancelável (#14).
- `LoggingMiddleware`: uma linha por requisição em `os.Logger`, sem corpos e com credenciais omitidas (#14).

### Documentação
- README e `DOCUMENTATION.md` reescritos para a API nova, com guia de migração da 3.x (#18).
- Os exemplos da documentação são compilados no CI por `Scripts/check-doc-snippets.sh` (#18).
- Removidos `ANALYSIS.md` e `RESUMO_ATUALIZACAO.md`, que descreviam a migração 1.x → 2.0 (#18).

### Deprecated
- A API da linha 3.x fica marcada como deprecated e sai na 5.0: `NetworkManager`, `NetworkManagerProtocol`, `RequestConfig`, `RequestConfigProtocol`, `NetworkRouteProtocol`, `ParameterEncoding`, `NetworkProviderType`, `ErrorHandler`, `NetworkErrors`, `NetworkErrorsProtocol`, `DefaultError`, `ResponseHeader` e `ResourceCreated` (#15).

### Removido
- **Breaking:** API de callback `request(with:completion:)`, `receive(on:)` e o parâmetro `queue` de `NetworkManager.init`, anunciados para remoção desde a 2.0 (#15).
- **Breaking:** `enum MLNetworkLayer { case VERSION }`; a versão passa a ser `MLNetworkLayerVersion.current`. Um tipo com o nome do módulo impedia escrever `MLNetworkLayer.Request` (#17).
- **Breaking:** `NetworkStub`, `ResponseErrors` e `RequestConfigProtocol.sampleData`, que não tinham uso (#17).
- **Breaking:** as extensões em `Data` (`value`, `toString()`, `toBase64()`), `URLComponents.setQueryItems(with:)` e `URLRequest.curlString` deixam de ser públicas (#17).

### Corrigido
- O log de debug de `NetworkManager` removia as barras de URLs no JSON (`\/`); agora mostra `/` (#17).

### Alterado
- **Breaking:** `swift-tools-version` 6.2 (Xcode 26+). As plataformas mínimas não mudam (#16).
- O pacote adota `NonisolatedNonsendingByDefault`, `InferIsolatedConformances`, `ExistentialAny`, `InternalImportsByDefault` e `MemberImportVisibility` (#16).
- `NetworkManager.request(with:)` assíncrono passa a ser declarado `@concurrent`, mantendo rede e decodificação fora do actor de quem chama.

## [3.0.1] - 2026-11-30

### Corrigido
- `PATCH` e `TRACE` eram enviados em minúsculas; o método passa a usar o valor HTTP exato (#2).
- Status HTTP sem case em `HTTPErrors` (409, 422, 429, 503…) chegava como `decoderFailure` (-1001). `ErrorHandler.code` passa a trazer o status real, nas APIs `async` e de callback (#3).
- A API `async` descartava o corpo de erro do servidor. `errorDescription` e `errorCode` voltam a refletir a resposta `{message, code}` (#4).
- `parameters` com valores que não são JSON (`UUID`, `Date`) em `.body` derrubavam o processo. A requisição agora falha com `ErrorHandler`, sem ser enviada (#6).

### Alterado
- Cancelar a `Task` que aguarda `request(with:)` lança `CancellationError` em vez de `ErrorHandler` (#5).
- `RequestConfig.debugMode` passa a ser `false` por padrão; o log de corpo e cURL só aparece quando pedido (#7).

### Interno
- Testes dos caminhos de erro do `NetworkManager` (#8).
- CI no Xcode estável mais recente (#9).
- Release por tag com `Scripts/release.sh` e o workflow `Release` (#10).

## [3.0.0] - 2026-04-17

### Adicionado
- Testes com **Swift Testing** (`@Test`, `#expect`, `#require`), em ficheiros por domínio sob `Tests/MLNetworkLayerTests/`.
- Infra de mock HTTP por token (`TestURLProtocolMock`) para execução paralela segura nos testes.
- Novos casos: `ErrorHandler` com corpo JSON de erro; `RequestConfig` com `provider: .stub` e `bundleClass`.

### Alterado
- **`MLNetworkLayer.VERSION`:** `3.0.0`.
- Mensagens de *deprecation* da API baseada em callbacks: remoção **reagendada para a versão 4.0** (na v2.0 estava anunciada para a v3.0; a v3.0 mantém compatibilidade e alinha o roadmap à v4.0).

### Documentação
- `README.md`, `DOCUMENTATION.md` e exemplos SPM atualizados para `from: "3.0.0"`.
- Secção de migração **De 2.x para 3.0** no README.

## [2.0.0] - 2025-10-12

### 🚀 Adicionado

#### Swift 6 Modernization
- **Swift 6.0+** suporte completo com strict concurrency checking
- **async/await** API moderna para todas as requisições de rede
- **Sendable** conformance em todos os tipos públicos para garantir thread-safety
- Suporte para **visionOS 1.0+**
- Configuração de plataformas mínimas (iOS 15, macOS 12, tvOS 15, watchOS 8)

#### Concurrency & Thread Safety
- Novo método `request(with:) async throws -> (T, H?)` usando Swift Concurrency
- `NetworkManager` agora é `@unchecked Sendable`
- Todos os protocolos agora herdam de `Sendable`
- Closures de completion marcados com `@Sendable`
- Propriedades imutáveis onde possível para melhor thread-safety

#### Testes
- Suite completa de testes unitários (35+ testes)
- Testes de conformidade Sendable
- Testes de async/await
- Testes de todas as extensões
- Testes de configuração e erros
- Cobertura de código significativamente aumentada

#### Documentação
- `DOCUMENTATION.md` - Guia completo de uso
- `ANALYSIS.md` - Análise técnica detalhada e roadmap
- `README.md` - Completamente reescrito com exemplos modernos
- `CHANGELOG.md` - Este arquivo
- Exemplos de uso com async/await
- Guia de migração de versões anteriores

### 🔧 Corrigido

#### Bug Crítico
- **Corrigido bug crítico** em `Data+Extension.swift` onde a lógica estava invertida
  - ANTES: Retornava `"{}"` quando data NÃO estava vazio
  - AGORA: Retorna `"{}"` apenas quando data está vazio (comportamento correto)

#### Melhorias
- `fatalError` substituído por `assertionFailure` em `RequestConfig` (não crasheia em produção)
- Corrigido typo "bundleCalss" → "bundleClass"
- `queue` em `NetworkManager` agora é `let` ao invés de `var`
- Método `receive(on:)` marcado como deprecated (será removido na v3.0)

### ⚠️ Deprecated

- Método `request(with:completion:)` callback-based marcado como deprecated
  - Use a versão async/await: `request(with:) async throws`
  - Será removido na versão 3.0
- Método `receive(on:)` marcado como deprecated
  - Use async/await com contexto de tasks
  - Será removido na versão 3.0

### 🔄 Mudanças

#### Breaking Changes
- Versão mínima do Swift atualizada de 5.10 para 6.0
- Plataformas mínimas atualizadas:
  - iOS 12+ → iOS 15+
  - macOS 10.13+ → macOS 12+
  - tvOS 12+ → tvOS 15+
  - watchOS 5+ → watchOS 8+
- API callback-based agora é legacy (mas ainda suportada)
- Strict concurrency checking habilitado

#### Internal Changes
- `decoder` em `NetworkManager` agora é imutável
- Melhor tratamento de erros na versão async
- Uso de `URLSession.data(for:)` ao invés de `dataTask`
- Remoção de uso manual de `DispatchQueue` na versão async

### 📊 Métricas

**Antes (v1.1.0):**
```
Swift Version:        5.10
Concurrency:          Callbacks only
Thread Safety:        Manual (DispatchQueue)
Test Coverage:        ~0%
Sendable:             ❌
Bugs Conhecidos:      1 crítico
Documentação:         Mínima
```

**Depois (v2.0.0):**
```
Swift Version:        6.0+
Concurrency:          async/await + Sendable
Thread Safety:        ✅ Swift 6 Strict Mode
Test Coverage:        não medida (41,8% das linhas na 3.0.0)
Sendable:             ✅
Bugs Conhecidos:      0
Documentação:         Completa
```

### 🎯 Próximos Passos (v2.x)

- [ ] Typed throws para erros mais específicos
- [ ] Retry automático configurável
- [ ] Request interceptors
- [ ] Response caching
- [ ] Upload de arquivos (multipart/form-data)
- [ ] Download com progresso
- [ ] WebSocket support
- [ ] CI/CD pipeline

---

## [1.1.0] - Data Anterior

### Adicionado
- Suporte básico a requisições HTTP
- Configuração via `RequestConfig`
- Sistema de erros com `NetworkErrors` e `ErrorHandler`
- Debug mode com logs
- Extensões úteis para `Data`, `URLRequest`, etc.

### Conhecido
- Bug na lógica de `Data.value` extension

---

## [1.0.0] - Data Inicial

### Adicionado
- Versão inicial do MLNetworkLayer
- Suporte básico a GET, POST, PUT, DELETE
- Protocol-oriented architecture
- Callback-based API

---

## 🔗 Links Úteis

- [Swift 6 Release Notes](https://www.swift.org/blog/announcing-swift-6/)
- [Migration Guide to Swift 6](https://www.swift.org/migration/documentation/migrationguide/)
- [Swift Concurrency](https://docs.swift.org/swift-book/LanguageGuide/Concurrency.html)

---

**Legenda:**
- 🚀 Adicionado - Novas features
- 🔧 Corrigido - Bug fixes
- 🔄 Mudanças - Changes em código existente
- ⚠️ Deprecated - Features que serão removidas
- 💥 Removido - Features removidas
- 🔒 Segurança - Security fixes

