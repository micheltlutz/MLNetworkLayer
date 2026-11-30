# ML Network Layer

A Claude Code plugin with one skill, `using-ml-network-layer`, for Swift apps that call HTTP APIs with the [MLNetworkLayer](https://github.com/micheltlutz/ml-network-layer) package.

It is what an agent should check **before reading the package source**: the API of 4.x and 5.x on one page, the concurrency rules that stop the build, and a symptom-to-fix table.

## What the skill does

It triggers when a project depends on MLNetworkLayer, or when Swift code uses `APIClient`, `Request`, `NetworkError`, a transport or a middleware. It tells the agent to:

1. read the resolved version from `Package.resolved` (3.x has a different API, and 5.x no longer has the 3.x types);
2. describe routes as `Request<Response>` values and send them through one `APIClient`;
3. apply the rules that the compiler enforces in modules where MainActor is the default isolation (`nonisolated` models, typed `catch`);
4. map `NetworkError` to the app's own error in one place, decoding the server's error body itself;
5. test with an `HTTPTransport` that returns fixed responses, and build with zero warnings before saying it is done.

## Install

```text
/plugin marketplace add micheltlutz/ml-network-layer
/plugin install ml-network-layer@ml-network-layer
```

On Claude Code 2.1.275 or later, one step: `/plugin install ml-network-layer --marketplace micheltlutz/ml-network-layer`.

Without a GitHub SSH key, set `CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1` so installs from inside a session clone over HTTPS.

## Other agents

The skill is plain Markdown. Point any agent at `skills/using-ml-network-layer/SKILL.md`. In a project that depends on the package, the same file is already on disk in the SwiftPM checkout:

- `swift build`: `.build/checkouts/<repository name>/plugins/ml-network-layer/skills/using-ml-network-layer/SKILL.md`
- Xcode: `<DerivedData>/<project>/SourcePackages/checkouts/<repository name>/plugins/...`

That copy always matches the version the project resolved.

## What it runs, sends and fetches

Nothing. The plugin is plain Markdown. It has no hooks, no MCP servers, no scripts, no commands and no network access, and it collects no data. See [PRIVACY.md](PRIVACY.md).

## Working on it

Try it without installing:

```bash
claude --plugin-dir plugins/ml-network-layer
```

Validate both manifests from the repository root:

```bash
claude plugin validate .
claude plugin validate plugins/ml-network-layer
```

The skill is tested with the questions and the application task in [`docs/skill-checks.md`](../../docs/skill-checks.md). Re-run them when the skill or the public API changes, and raise `version` in `.claude-plugin/plugin.json`: installed copies are only updated when the version changes.

`icon.svg` is the source of `icon.png` (1024 × 1024): `rsvg-convert -w 1024 -h 1024 icon.svg -o icon.png`.

## Links

- Source and issues: <https://github.com/micheltlutz/ml-network-layer>
- Package guide and 3.x → 4.0 migration: [`DOCUMENTATION.md`](../../DOCUMENTATION.md)

## License

MIT. See [LICENSE](LICENSE).
