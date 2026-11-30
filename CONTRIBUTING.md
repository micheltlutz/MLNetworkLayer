# Contribuindo

Este guia explica como propor mudanças no MLNetworkLayer. Ao participar, você concorda com o [Código de Conduta](CODE_OF_CONDUCT.md).

## Antes de começar

- **Bug ou ideia:** abra uma [issue](../../issues/new/choose) usando o formulário correspondente.
- **Mudança de API ou de comportamento:** combine na issue antes de abrir o PR.
- **Vulnerabilidade:** não abra issue; siga a [política de segurança](SECURITY.md).

## Ambiente

- Xcode 26+ e Swift 6.2+.
- Sem dependências externas: `swift build` e `swift test` bastam.

Antes de abrir o PR, rode o que o CI roda:

```bash
swift build --build-tests
swift test
Scripts/release.test.sh
Scripts/doc-snippets.test.sh
Scripts/check-doc-snippets.sh
```

## Como o código é escrito

- **Teste primeiro.** Toda correção vem com um teste que falhava antes dela; toda regra nova tem um teste que a prova.
- **Sem avisos de compilação**, inclusive nos testes.
- **Concorrência estrita.** O pacote compila em modo Swift 6 com as upcoming features do `Package.swift`. Código novo não usa `@unchecked Sendable`.
- **API pública documentada** com `///`, em português.
- **Sem texto para o usuário final** na biblioteca: erros carregam dados, e o app decide o que mostrar.
- **Skill para agentes de IA.** Mudou a API pública? Atualize `plugins/ml-network-layer/skills/using-ml-network-layer/SKILL.md`, repita os testes de [`docs/skill-checks.md`](docs/skill-checks.md) e suba a `version` do `plugin.json`.
- **Exemplos que compilam.** Blocos abertos com ` ```swift ` no `README.md` e no `DOCUMENTATION.md` são compilados no CI. Para trechos que não formam um programa (fragmentos, código da API antiga), abra o bloco com ` ```swift ignore `.

## Commits e pull requests

- Mensagens em português, com prefixo: `feat:`, `fix:`, `refactor:`, `docs:`, `ci:`, `chore:`. Use `!` depois do prefixo quando a mudança quebra a API.
- Um PR por assunto, ligado à issue com `Closes #N`.
- Toda mudança visível para quem usa o pacote entra no `CHANGELOG.md`.
- O PR precisa passar no CI.

## Releases

Os releases são feitos pelo mantenedor; o passo a passo está no [README](README.md#publicando-uma-versão).
