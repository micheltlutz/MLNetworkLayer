#!/usr/bin/env bash
# Testes dos scripts de release, usando repositórios descartáveis.
# Uso: Scripts/release.test.sh
set -uo pipefail

scripts="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

# Isola os repositórios de teste da configuração git de quem executa (assinatura, hooks, identidade).
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=Teste GIT_AUTHOR_EMAIL=teste@example.invalid
export GIT_COMMITTER_NAME=Teste GIT_COMMITTER_EMAIL=teste@example.invalid

pass() { echo "ok   - $1"; }
flunk() { echo "FAIL - $1"; [[ $# -gt 1 ]] && echo "       $2"; failures=$((failures + 1)); }

# expect_refusal <nome> <trecho esperado no stderr> <comando...>
expect_refusal() {
    local name="$1" pattern="$2" err status
    shift 2
    err="$("$@" 2>&1 >/dev/null)"
    status=$?
    if [[ $status -ne 0 && "$err" == *"$pattern"* ]]; then
        pass "$name"
    else
        flunk "$name" "status=$status stderr=$err"
    fi
}

# make_root <dir> <versão no código> <conteúdo do CHANGELOG>
make_root() {
    mkdir -p "$1/Sources/MLNetworkLayer"
    printf 'public enum MLNetworkLayerVersion {\n    public static let current = "%s"\n}\n' "$2" \
        > "$1/Sources/MLNetworkLayer/MLNetworkLayerVersion.swift"
    printf '%s\n' "$3" > "$1/CHANGELOG.md"
}

changelog='# Changelog

## [1.2.3] - 2026-01-02

### Corrigido
- Primeira correção.
- Segunda correção.

## [1.2.2] - 2026-01-01

### Corrigido
- Correção antiga.

---

## [1.0.0] - 2025-01-01
- Inicial.'

# ---------------------------------------------------------------- release-check.sh

make_root "$work/current" "1.2.3" "$changelog"
make_root "$work/older" "1.2.2" "$changelog"
make_root "$work/unlisted" "2.0.0" "$changelog"
make_root "$work/empty" "3.0.0" '# Changelog

## [3.0.0] - 2026-02-01

## [1.2.3] - 2026-01-02
- Algo.'

expected='### Corrigido
- Primeira correção.
- Segunda correção.'
out="$("$scripts/release-check.sh" 1.2.3 "$work/current" 2>/dev/null)"
status=$?
if [[ $status -eq 0 && "$out" == "$expected" ]]; then
    pass "release-check imprime só a seção da versão pedida"
else
    flunk "release-check imprime só a seção da versão pedida" "status=$status saída=$out"
fi

expected='### Corrigido
- Correção antiga.'
out="$("$scripts/release-check.sh" 1.2.2 "$work/older" 2>/dev/null)"
status=$?
if [[ $status -eq 0 && "$out" == "$expected" ]]; then
    pass "release-check descarta o separador --- no fim da seção"
else
    flunk "release-check descarta o separador --- no fim da seção" "status=$status saída=$out"
fi

expect_refusal "release-check recusa versão diferente da do código" "MLNetworkLayerVersion.current" \
    "$scripts/release-check.sh" 1.2.4 "$work/current"
expect_refusal "release-check recusa versão sem seção no CHANGELOG" "CHANGELOG" \
    "$scripts/release-check.sh" 2.0.0 "$work/unlisted"
expect_refusal "release-check recusa seção vazia no CHANGELOG" "CHANGELOG" \
    "$scripts/release-check.sh" 3.0.0 "$work/empty"
expect_refusal "release-check recusa prefixo v" "inválida" \
    "$scripts/release-check.sh" v1.2.3 "$work/current"

# ---------------------------------------------------------------- release.sh

# new_repo <nome>: remoto bare + clone em main com o pacote mínimo já enviado. Imprime o caminho do clone.
new_repo() {
    local remote="$work/$1.git" clone="$work/$1"
    git init --quiet --bare -b main "$remote"
    git init --quiet -b main "$clone"
    make_root "$clone" "1.2.3" "$changelog"
    mkdir -p "$clone/Scripts"
    cp "$scripts/release.sh" "$scripts/release-check.sh" "$clone/Scripts/" 2>/dev/null
    git -C "$clone" add -A
    git -C "$clone" commit --quiet -m "fixture"
    git -C "$clone" remote add origin "$remote"
    git -C "$clone" push --quiet origin main
    echo "$clone"
}

# release <clone> <comando de teste> <versão>
release() { (cd "$1" && RELEASE_TEST_COMMAND="$2" Scripts/release.sh "$3"); }

remote_has_tag() { git -C "$1.git" rev-parse -q --verify "refs/tags/$2" >/dev/null 2>&1; }

repo="$(new_repo happy)"
release "$repo" true 1.2.3 >/dev/null 2>&1
status=$?
if [[ $status -eq 0 && "$(git -C "$repo.git" cat-file -t refs/tags/1.2.3 2>/dev/null)" == "tag" ]]; then
    pass "release cria tag anotada e envia ao remoto"
else
    flunk "release cria tag anotada e envia ao remoto" "status=$status"
fi
expect_refusal "release recusa tag que já existe" "já existe" release "$repo" true 1.2.3

# O comando de teste deixa um marcador e sai com 3: prova que foi executado e que a falha interrompe o release.
repo="$(new_repo failing-tests)"
printf '#!/usr/bin/env bash\ntouch "%s/tests-ran"\nexit 3\n' "$work" > "$work/failing-tests.sh"
chmod +x "$work/failing-tests.sh"
release "$repo" "$work/failing-tests.sh" 1.2.3 >/dev/null 2>&1
status=$?
if [[ $status -eq 3 && -e "$work/tests-ran" ]] && ! remote_has_tag "$repo" 1.2.3 && [[ -z "$(git -C "$repo" tag)" ]]; then
    pass "release não cria tag quando os testes falham"
else
    flunk "release não cria tag quando os testes falham" "status=$status"
fi

repo="$(new_repo dirty)"
echo "rascunho" >> "$repo/CHANGELOG.md"
expect_refusal "release recusa árvore com alterações" "não commitadas" release "$repo" true 1.2.3
remote_has_tag "$repo" 1.2.3 && flunk "árvore suja não pode gerar tag"

repo="$(new_repo branch)"
git -C "$repo" switch --quiet -c feature
expect_refusal "release recusa branch diferente de main" "main" release "$repo" true 1.2.3

repo="$(new_repo ahead)"
git -C "$repo" commit --quiet --allow-empty -m "não enviado"
expect_refusal "release recusa main local diferente do remoto" "difere" release "$repo" true 1.2.3

repo="$(new_repo mismatch)"
expect_refusal "release recusa versão diferente da do código" "MLNetworkLayerVersion.current" release "$repo" true 9.9.9
remote_has_tag "$repo" 9.9.9 && flunk "versão divergente não pode gerar tag"

echo
if [[ $failures -eq 0 ]]; then
    echo "Todos os testes de release passaram."
else
    echo "$failures teste(s) de release falharam."
    exit 1
fi
