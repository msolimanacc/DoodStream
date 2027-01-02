# DoodStream Code Snippets

External code sample files referenced by `x-codeSamples` in [`spec/openapi.yaml`](../openapi.yaml) for the Scalar interactive API reference.

## Directory Convention

```text
spec/snippets/<lang>/<operationId>.<ext>
```

Each operation in `spec/openapi.yaml` references its snippet relative to `spec/`:

```yaml
x-codeSamples:
  - lang: shell
    label: cURL
    source:
      $ref: "./snippets/curl/<operationId>.sh"
```

## Milestone Rollout

| Milestone | Language Folder | Extension | Status |
| --- | --- | --- | --- |
| Milestone 1 | `curl/` | `.sh` | Complete (21 operations) |
| Milestone 2 | `csharp/`, `typescript/`, `python/`, `go/` | `.cs`, `.ts`, `.py`, `.go` | Complete (21 operations each; 84 snippets) |
| Milestone 3 | `java/`, `php/`, `rust/`, `ruby/`, `elixir/` | `.java`, `.php`, `.rs`, `.rb`, `.ex` | Complete (21 operations each; 105 snippets) |
| Milestone 4 | `kotlin/`, `swift/`, `dart/` | `.kt`, `.swift`, `.dart` | Complete (21 operations each; 63 snippets) |

Total: **273 snippets** across 13 languages (`shell` + 12 first-class SDKs) × 21 operations.

## Security Note

Always reference API keys via environment variable placeholders (e.g., `$DOODSTREAM_API_KEY`). Never commit real or key-like credentials in snippet files.
