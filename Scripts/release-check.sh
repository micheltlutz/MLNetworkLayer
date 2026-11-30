#!/usr/bin/env bash
# Confere se uma versão está pronta para release e imprime as notas dela (seção do CHANGELOG).
# Uso: Scripts/release-check.sh <X.Y.Z> [raiz do repositório]
set -euo pipefail

version="${1:-}"
root="${2:-$(cd "$(dirname "$0")/.." && pwd)}"

fail() {
    echo "release-check: $*" >&2
    exit 1
}

[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || fail "versão inválida '$version' (esperado X.Y.Z, sem prefixo v)"

source_version="$(sed -nE 's/^[[:space:]]*public static let current = "([^"]+)".*/\1/p' \
    "$root/Sources/MLNetworkLayer/MLNetworkLayerVersion.swift")"
[[ "$source_version" == "$version" ]] \
    || fail "MLNetworkLayerVersion.current é '$source_version', mas a versão pedida é '$version'"

# Linhas entre "## [versão]" e o próximo "## [", sem linhas em branco nem "---" nas pontas.
notes="$(awk -v version="$version" '
    index($0, "## [" version "]") == 1 { found = 1; next }
    found && /^## \[/ { exit }
    found { lines[++count] = $0 }
    END {
        while (count > 0 && lines[count] ~ /^[[:space:]]*(---)?[[:space:]]*$/) count--
        first = 1
        while (first <= count && lines[first] ~ /^[[:space:]]*$/) first++
        for (i = first; i <= count; i++) print lines[i]
    }
' "$root/CHANGELOG.md")"

[[ -n "$notes" ]] || fail "CHANGELOG.md não tem a seção '## [$version]' com conteúdo"

printf '%s\n' "$notes"
