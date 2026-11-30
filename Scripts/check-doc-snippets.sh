#!/usr/bin/env bash
# Compila os exemplos Swift da documentação contra o pacote, para que não envelheçam.
#
# Uso:
#   Scripts/check-doc-snippets.sh [arquivo.md ...]     compila os exemplos (padrão: README.md e DOCUMENTATION.md)
#   Scripts/check-doc-snippets.sh --extract arquivo.md  imprime o programa montado a partir do arquivo
#
# Cada arquivo vira um programa: os blocos abertos com ```swift são concatenados na ordem em que aparecem,
# então um bloco pode usar o que os anteriores declararam. Blocos abertos com ```swift ignore ficam de fora
# (trechos de Package.swift, código da API antiga, fragmentos).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"

extract() {
    [[ -f "$1" ]] || { echo "check-doc-snippets: arquivo não encontrado: $1" >&2; return 1; }
    awk '
        !inside && $0 == "```swift" { inside = 1; if (printed) print ""; printed = 1; next }
        inside && $0 == "```"        { inside = 0; next }
        inside                       { print }
    ' "$1"
}

if [[ "${1:-}" == "--extract" ]]; then
    extract "${2:-}"
    exit
fi

files=("$@")
[[ ${#files[@]} -gt 0 ]] || files=("$root/README.md" "$root/DOCUMENTATION.md")

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

targets=""
index=0
for file in "${files[@]}"; do
    program="$(extract "$file")"
    [[ -n "$program" ]] || continue
    index=$((index + 1))
    mkdir -p "$work/Sources/Doc$index"
    printf 'import Foundation\nimport MLNetworkLayer\n\n%s\n' "$program" > "$work/Sources/Doc$index/main.swift"
    targets+="        .executableTarget(name: \"Doc$index\", dependencies: [library]),"$'\n'
    echo "Doc$index <- $file"
done

[[ $index -gt 0 ]] || { echo "check-doc-snippets: nenhum exemplo Swift encontrado" >&2; exit 1; }

# A identidade de um pacote local é o nome do diretório, que pode não ser o nome do produto
# (o repositório é `ml-network-layer`, o produto é `MLNetworkLayer`): o produto é pedido pelos dois nomes.
cat > "$work/Package.swift" <<MANIFEST
// swift-tools-version: 6.2
import PackageDescription

let library: Target.Dependency = .product(name: "MLNetworkLayer", package: "$(basename "$root")")

let package = Package(
    name: "doc-snippets",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "$root")],
    targets: [
$targets    ]
)
MANIFEST

swift build --package-path "$work"
echo "Exemplos da documentação compilam."
