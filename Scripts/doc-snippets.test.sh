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

# O diretório do repositório pode ter um nome diferente do produto (o repositório é `ml-network-layer`,
# o produto é `MLNetworkLayer`). Um pacote mínimo com esse desencontro tem de compilar os exemplos.
repo="$work/nome-diferente-do-produto"
mkdir -p "$repo/Scripts" "$repo/Sources/MLNetworkLayer"
cp "$scripts/check-doc-snippets.sh" "$repo/Scripts/"
cat > "$repo/Package.swift" <<'MANIFEST'
// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "MLNetworkLayer",
    products: [.library(name: "MLNetworkLayer", targets: ["MLNetworkLayer"])],
    targets: [.target(name: "MLNetworkLayer")]
)
MANIFEST
echo 'public let marker = "ok"' > "$repo/Sources/MLNetworkLayer/Marker.swift"
printf '# Exemplo\n\n```swift\nprint(marker)\n```\n' > "$repo/README.md"
printf '# Guia\n\n```swift\nlet copy = marker\nprint(copy)\n```\n' > "$repo/DOCUMENTATION.md"

output="$(bash "$repo/Scripts/check-doc-snippets.sh" 2>&1)"
status=$?
if [[ $status -eq 0 ]]; then
    echo "ok   - compila os exemplos quando o diretório não tem o nome do produto"
else
    echo "FAIL - compila os exemplos quando o diretório não tem o nome do produto"
    echo "$output" | grep -E 'error' | head -3 | sed 's/^/       /'
    failures=$((failures + 1))
fi

echo
if [[ $failures -eq 0 ]]; then
    echo "Todos os testes de exemplos passaram."
else
    echo "$failures teste(s) de exemplos falharam."
    exit 1
fi
