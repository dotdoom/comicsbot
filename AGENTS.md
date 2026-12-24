# AGENTS.md

Rendering API server for comicslate.org (a DokuWiki site). It logs in to
DokuWiki over XML-RPC, scans the wiki menus to build a comic catalog, renders
individual strip pages to WebP images with headless Chrome (Puppeteer), and
serves a small JSON + image HTTP API used by the comicslate.org clients
(comicslate.org server and the Android app, User-Agent `org.dasfoo.comicslate`).

## Commands

Requires Node 24 (`engines` in `package.json`). Dev environment comes from
`flake.nix`: run `nix develop` first (provides Node 24 plus a C/C++ toolchain
that native npm deps like `sharp` need to compile). The shell also sets
`CHROME_EXECUTABLE_PATH` to nixpkgs `chromium`, exactly like production does —
the Chrome Puppeteer downloads into `.cache/` cannot start on NixOS (its
unpatched ELF interpreter `/lib64/ld-linux-x86-64.so.2` does not exist), so
don't fight it, just use the shell's chromium.

| Task | Command |
| --- | --- |
| Install deps + download Chrome | `npm ci` (Chrome binary lands in `.cache/puppeteer/`) |
| Compile TypeScript | `npm run compile` (or `npm run build`) → `build/` |
| Run server | `npm run start` (= `node build/src/server.js`) |
| Build Nix package | `nix build .#comicsbot` → `bin/comicsbot` (needs `COMICSBOT_CONFIG` and `CHROME_EXECUTABLE_PATH`) |
| Lint + format check | `npm run check` (gts) |
| Lint + autofix | `npm run fix` (gts) |

There are **no tests** in this repo (`test/` does not exist despite being
referenced in tsconfig). Verification is manual: hit
`http://localhost:8081/comics/sci-fi:freefall/strips/0001/render` after
startup.

Style is Google TypeScript Style (gts): 2-space indent, single quotes, trailing
commas, semicolons. Prettier config re-exports gts's. Unused vars must be
prefixed with `_` (eslint override).

## Setup gotcha

The server will not start without `config/config.json` (gitignored; copy from
`config/config.example.json`). It contains DokuWiki credentials, port, cache
page name, banned-comic regexes, and render directories. Real-world values on
comicslate.org's host differ from the example (paths under `/var/www/...`).

All source files use top-level `await` inside a single IIFE in `server.ts`; a
rejected promise there exits with code 1 (Node doesn't do that by itself).

## Architecture

```
server.ts        bootstrap: launch browser, XML-RPC login, wire everything, listen
  ├─ doku.ts      thin Promise wrapper over DokuWiki XML-RPC API (dokuwiki.*, wiki.*)
  ├─ render.ts    Renderer: Puppeteer page → clip → sharp → WebP file on disk
  ├─ comicslate.ts  domain model: Comicslate (catalog scan/cache), PageId, strips
  └─ app.ts       Express 5 routes, JSON API, language negotiation, error handler
config/render.js  findRect(): runs INSIDE the browser page, returns clip rect
config/config.json runtime config (gitignored)
```

Flow: `Comicslate.initialized` scan reads `*:menu` pages → parses comic entries
→ validates each comic by rendering its first strip → serializes the whole
catalog as JSON into a DokuWiki page (`app.cachePage` in config) wrapped in
`<code>...<code>`. Rescans every 10 min on a timer. Requests then resolve
`PageId(language, comicId, stripId)` → DokuWiki page URL with
`?do=export_xhtml` → `Renderer.renderSinglePage` → WebP file served via
`res.sendFile`.

### Non-obvious behaviors

- **Config location is overridable via the `COMICSBOT_CONFIG` env var**
  (production points it at a sops-decrypted file under `/run/secrets`; dev
  just uses `config/config.json` in the checkout).
- **`render.renderScript` (required config) is a writable path**, seeded at
  startup from the bundled `config/render.js` if absent. On the server it
  lives in the web-editable area, so crop rules can be tweaked at runtime
  without rebuilding; the store copy only serves as the factory default.
- **Relative config paths are load-bearing.** `server.ts` requires
  `'../../config/config.json'` and `Renderer` requires `'../../config/render.js'`
  relative to the *compiled* file, so the app only works when run as
  `node build/src/server.js` (dev) or the packaged `bin/comicsbot` wrapper,
  both with this layout.
- **`config/render.js` executes in the page**, not in Node. Its `findRect` must
  return an object with x/y/width/height (DOMRect). It is `require`-cache-busted
  before every render, so edits take effect without restart.
- **Browser launch failure is non-fatal**: login/API keep working, renders
  throw "Rendering disabled". `CHROME_EXECUTABLE_PATH` env var overrides the
  Puppeteer-downloaded binary (used in deployment).
- `process.title = 'comicsbot'` is set on purpose: the systemd unit greps for
  it. Don't remove.
- **Rendering concurrency is hardcoded to 1** (`RenderTracker.concurrency`) with
  a 10 ms spin-wait; nav timeout is raised to 300 s because scans queue many
  renders. Multiple concurrent renders lock the browser — hence the limit.
- **`doku.address` config** makes both Chrome (`--host-resolver-rules=MAP`) and
  the XML-RPC client resolve the wiki host to a local address while keeping the
  original `Host` header. This is how prod renders against localhost nginx.
- **Catalog shrink guard**: a freshly scanned language list smaller than half the
  cached one is discarded (wiki hiccup protection). If scans keep failing, look
  here before blaming the parser.
- **Image cache is on-disk existence only.** Rendered file name derives from the
  URL: `:` → `/`, `.` → `__dot__`, `@<rev>` suffix, under `render.baseDirectory`
  (e.g. `.../u/sci-fi/freefall/strips/0001@12345.webp`). Cache hit =
  `fs.existsSync`; `?refresh` query param forces re-render. The `rev` param
  name is shared constant `Renderer.versionParameterName`.
- **`doku.ts` patches `xmlrpc.dateFormatter.ISO8601`** at import time to work
  around baalexander/node-xmlrpc#152. Keep the patch when upgrading `xmlrpc`.
- Login retries forever every 5 s at startup; the process never exits on
  signals without closing the browser first (`on_exit.ts`, `handleSIG*` all
  false in Puppeteer launch).
- Startup is slow on first run: full catalog scan renders the first strip of
  every comic before `app.express.listen`.
- `?id=...&rev=` embed endpoints (`/embed.webp`, `/embed.json`) power
  og:image/oembed on wiki pages; unexpected extra query params on
  `/embed.webp` return a rubber-duck redirect (debug aid).
- Language selection (`clientLanguage` middleware in app.ts) weights
  `Accept-Language` by number of comics per language, storing result in
  `res.locals.language`. Comic IDs in the catalog are stored *without* the
  language prefix; `PageId.toString()` adds it back.
- `GET /comics/:comicId/strips/:stripId` content-negotiates on User-Agent:
  `org.dasfoo.comicslate*` gets the rendered WebP binary with the strip JSON
  base64-encoded in `X-Comicslate-Strip` header; everyone else gets JSON.
- `sightengine` block in `config.example.json` is unused by current code.

## API surface

- `GET /comics` — catalog for negotiated language
- `GET /comics/:comicId/strips` — strip id list
- `GET /comics/:comicId/strips/:stripId` — strip JSON (or image for app UA)
- `GET /comics/:comicId/strips/:stripId/render` — rendered WebP (`?refresh` forces)
- `GET /embed.webp?id=&rev=`, `GET /embed.json?id=&rev=` — oembed endpoints
- `GET /stats` — renderer version + render counters

All JSON goes through the `jsonApi` wrapper (auto `res.json` + 30 min
Cache-Control); handlers return values instead of writing responses. Thrown
errors become 503 via the terminal `errorHandler` — anything registered after
it will never run.

## Related repos

- `~/src/comicslate` — comicslate.org server (NixOS deployment of this and the
  wiki config; where comicsbot runs in prod).
- Client app: dasfoo/comicslate Android app (UA `org.dasfoo.comicslate`).

## Deployment notes

- Runs on the comicslate.org host (see `~/src/comicslate`); production config
  lives there, not in this repo.
- Git remote: `github.com/dotdoom/comicsbot`. Puppeteer Chrome downloads into
  repo-local `.cache/` (`.puppeteerrc.cjs`), so rebuilds don't refetch it.
