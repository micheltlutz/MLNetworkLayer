#!/usr/bin/env bash
# Cria a tag anotada de uma versão e a envia ao remoto.
# O workflow .github/workflows/release.yml publica o GitHub Release a partir da tag.
# Uso: Scripts/release.sh <X.Y.Z>
#
# Variáveis opcionais: RELEASE_REMOTE (origin), RELEASE_BRANCH (main), RELEASE_TEST_COMMAND (swift test).
set -euo pipefail

version="${1:-}"
remote="${RELEASE_REMOTE:-origin}"
branch="${RELEASE_BRANCH:-main}"

fail() {
    echo "release: $*" >&2
    exit 1
}

[[ -n "$version" ]] || fail "uso: Scripts/release.sh <X.Y.Z>"

root="$(git rev-parse --show-toplevel)"
cd "$root"

[[ "$(git rev-parse --abbrev-ref HEAD)" == "$branch" ]] \
    || fail "o release sai de '$branch'; a branch atual é '$(git rev-parse --abbrev-ref HEAD)'"
[[ -z "$(git status --porcelain)" ]] || fail "há alterações não commitadas"

git fetch --quiet --tags "$remote"
[[ "$(git rev-parse HEAD)" == "$(git rev-parse "$remote/$branch")" ]] \
    || fail "'$branch' local difere de '$remote/$branch'"

Scripts/release-check.sh "$version" "$root" >/dev/null

if git rev-parse -q --verify "refs/tags/$version" >/dev/null; then
    fail "a tag '$version' já existe"
fi

${RELEASE_TEST_COMMAND:-swift test}

git tag -a "$version" -m "MLNetworkLayer $version"
git push "$remote" "refs/tags/$version"

echo "Tag $version enviada. O workflow Release publica as notas a partir do CHANGELOG."
