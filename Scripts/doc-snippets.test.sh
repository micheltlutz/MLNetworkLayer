#!/usr/bin/env bash
# Testes da extração de exemplos feita por Scripts/check-doc-snippets.sh.
# Uso: Scripts/doc-snippets.test.sh
set -uo pipefail

scripts="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

check() {
    local name="$1" expected="$2" actual="$3"
    if [[ "$actual" == "$expected" ]]; then
        echo "ok   - $name"
    else
        echo "FAIL - $name"
        echo "       esperado: $(printf '%q' "$expected")"
        echo "       obtido:   $(printf '%q' "$actual")"
        failures=$((failures + 1))
    fi
}

cat > "$work/doc.md" <<'MARKDOWN'
# Título

Texto antes.

```swift
let a = 1
```

```bash
echo "não é Swift"
```

```swift ignore
let fragmento = naoCompila()
```

Texto no meio, com `código em linha` e ``` solto no texto.

```swift
let b = a + 1
    let recuado = b
```

```
bloco sem linguagem
```
MARKDOWN

expected='let a = 1

let b = a + 1
    let recuado = b'
check "extrai só os blocos swift, na ordem, preservando o recuo" \
    "$expected" "$("$scripts/check-doc-snippets.sh" --extract "$work/doc.md")"

printf 'Sem exemplos.\n\n```bash\nls\n```\n' > "$work/empty.md"
check "arquivo sem blocos swift gera programa vazio" \
    "" "$("$scripts/check-doc-snippets.sh" --extract "$work/empty.md")"

"$scripts/check-doc-snippets.sh" --extract "$work/inexistente.md" >/dev/null 2>&1
check "arquivo inexistente é erro" "1" "$?"

echo
if [[ $failures -eq 0 ]]; then
    echo "Todos os testes de exemplos passaram."
else
    echo "$failures teste(s) de exemplos falharam."
    exit 1
fi
