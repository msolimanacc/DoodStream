# DoodStream Static API Reference (Scalar UI)

This directory hosts the static entrypoint ([`index.html`](./index.html)) for the DoodStream OpenAPI 3.1.0 reference powered by `@scalar/api-reference@1.89.0`.

By design, **`spec/openapi.yaml` and `spec/snippets/` are NOT duplicated inside `docs/api/` in git.** Instead, both local previews and the GitHub Pages workflow assemble a flat staging directory containing `index.html`, `openapi.yaml`, and `snippets/`.

---

## Local Preview

Because `docs/api/index.html` loads `./openapi.yaml` and `spec/openapi.yaml` references code samples via relative `$ref` paths such as `./snippets/curl/getAccountInfo.sh`, stage the three artifacts into a temporary directory before starting a local HTTP server:

```bash
SITE_DIR="$(mktemp -d)"
cp docs/api/index.html "$SITE_DIR/index.html"
cp spec/openapi.yaml "$SITE_DIR/openapi.yaml"
cp -R spec/snippets "$SITE_DIR/snippets"

python3 -m http.server 8080 --directory "$SITE_DIR"
```

Then open `http://localhost:8080/` in your browser. Remove `"$SITE_DIR"` when finished.

---

## GitHub Pages Deployment

The `.github/workflows/docs-pages.yml` workflow builds the static Pages artifact using the exact same flat staging layout (`_site/`):

- `docs/api/index.html` -> `_site/index.html`
- `spec/openapi.yaml` -> `_site/openapi.yaml`
- `spec/snippets/` -> `_site/snippets/`

This keeps `spec/openapi.yaml` as the single source of truth while guaranteeing every external `$ref` resolves cleanly at runtime.

---

## Credential Safety & `hideTestRequestButton: true`

[`index.html`](./index.html) intentionally sets:

- `hideTestRequestButton: true`
- `showDeveloperTools: 'never'`
- `agent: { disabled: true }`
- `telemetry: false`

**Why "Test Request" is disabled by default:**

1. DoodStream endpoints authenticate via the `?key={api_key}` query parameter (and multipart `api_key` form field on upload nodes).
2. Browser requests to `https://doodapi.co/api` and dynamic CDN upload servers are blocked by CORS unless routed through a server-side proxy.
3. Routing live requests through a shared third-party CORS proxy would transmit a developer's `?key=` API key to third-party infrastructure.

Keeping `hideTestRequestButton: true` guarantees that static GitHub Pages documentation never sends user credentials to any third-party proxy, while still providing full endpoint documentation, schemas, SDK installation snippets, and copyable cURL examples.

---

## Opt-In: Self-Hosted Scalar Go Proxy (`proxy-scalar-com`)

If you host your own documentation instance and want interactive browser "Test Request" support without exposing API keys to third parties, deploy Scalar's open-source Go CORS proxy (`projects/proxy-scalar-com` in the [`scalar/scalar`](https://github.com/scalar/scalar/tree/main/projects/proxy-scalar-com) repository) on infrastructure you control:

1. **Run `proxy-scalar-com`** behind HTTPS on your own domain (for example, `https://proxy.example.com`):

   ```bash
   git clone https://github.com/scalar/scalar.git
   cd scalar/projects/proxy-scalar-com
   go run .
   ```

   Configure your reverse proxy / TLS terminator to restrict allowed origins (`Access-Control-Allow-Origin`) to your hosted documentation origin and strip or avoid logging query strings so `?key=` values are not persisted in access logs.

2. **Enable the Test Request button and point `proxyUrl` to your proxy** in your deployed `index.html`:

   ```js
   createApiReference('#app', {
     url: './openapi.yaml',
     theme: 'default',
     layout: 'modern',
     showDeveloperTools: 'never',
     agent: { disabled: true },
     telemetry: false,
     hideTestRequestButton: false,
     proxyUrl: 'https://proxy.example.com',
   })
   ```

Never commit a third-party `proxyUrl` into this repository's default `docs/api/index.html`.
