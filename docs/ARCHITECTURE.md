# Architecture

What koya is made of. The behaviour it exposes is in
[ADMIN-UI.md](ADMIN-UI.md), [API.md](API.md), [SCHEMA.md](SCHEMA.md),
[openapi.yaml](openapi.yaml) and [lisp-sdk.md](lisp-sdk.md); why it is this way
is in [../adr](../adr). Setting up to work on it is in
[CONTRIBUTING.md](../CONTRIBUTING.md).

## Three systems, one repository

| System | Holds | Licence |
|---|---|---|
| `koya-core` | the schema, its validation, the diff between two of them, content data (comparing it, dropping its nulls), JSON and name conversion, time, ULIDs | MIT |
| `koya-sdk` | the schema DSL and the HTTP client, behind one package that exports a site's API alone | MIT |
| `koya-server` | the admin UI, the delivery API, the admin API and the media store | AGPL |

`koya-sdk` and `koya-server` both depend on `koya-core` and not on each other,
which is why one repository holds all three. A site depends on `koya-sdk` alone;
`qlot` pulls it by git.

```
koya-core.asd  koya-sdk.asd  koya-server.asd  koya-spec.asd
qlfile  justfile  Dockerfile
.githooks/            ; pre-commit: just lint and just spec
adr/                  ; one file per design decision
docs/                 ; this, and the documents above
src/
  core/               ; the koya-core system (MIT): schema, schema-json, validate,
                      ; diff, data, json, case, time, ulid, and main, which
                      ; re-exports them
  sdk/                ; the koya-sdk system (MIT)
    main.lisp         ; the koya-sdk package: the site's API from config, client and core
    config.lisp       ; defmodel / defcustomfield / defwebhooks / current-schema
    client.lisp       ; plan / deploy / pull, get-list …, the admin API wrappers
  server/             ; the koya-server system (AGPL)
    main.lisp         ; the composition root: loads infra/, then web/
    log.lisp          ; log-info / log-warn / log-error, which every layer may use
    domain/           ; what koya is made of: content, media, revision, deploy,
                      ; key, id, webhook-delivery, references, query, errors,
                      ; image, totp, timezone, address, html, number
    usecases/         ; what koya does, knowing neither HTTP nor SQL, one file
                      ; per part: contents (writes), listing (the admin's reads),
                      ; delivery (the delivery API's reads), held (what data
                      ; holds, read together and named), revisions, spaces,
                      ; duplicate (and sync), schema (models and deploys), archive, media, webhooks,
                      ; keys, settings, auth, actor, system
      ports/          ; what the use cases need from outside: store, spaces,
                      ; deploys, contents, media, keys, webhooks, archives, settings,
                      ; sessions, config, presenters (the web's to implement), and main,
                      ; which lists them for main to check that infra implements
                      ; every one
    infra/            ; the ports, implemented: main (all of infra, as main loads it),
                      ; env, media-files, webhook-sender, archives, and
      db/             ;   main, connection, sql, migrations, schema.sql, schema-dump,
                      ;   content-query, schema-store, and one file per table
    web/              ; the way in: app, which mounts the routers below behind the middlewares
      lib/            ;   middlewares, http, auth, presenters, forms, media, paging,
                      ;   display, urls, assets, document, target, binds, health,
                      ;   list-content, route, toast, value-text
      pages/          ;   the admin UI (ningle-fbr: the directory is the URL), GET only
      ui/             ;   hsx components shared by pages: layout, icon, toast,
                      ;   elements at the top; content/ and media/ below
      api/            ;   the delivery API
      admin-api/      ;   the admin API
spec/                 ; mirrors src/: core/, sdk/, server/
assets/               ; style/ (Tailwind in and out), js/
```

Both `web/pages/` and the two API directories are file-routed: the path of the
file under them is the URL, and `<space>` in a directory name is a path parameter.

A component that more than one page draws is under `web/ui/`. A component that
only one page draws is in that page's file, next to the actions that answer with
it. See `adr/2026-09-27-shared-components-live-in-ui.md`.

### Layers

Each layer depends only on the ones inside it:

```
web  ──▶  usecases  ──▶  domain
            │ calls
            ▼
          ports  ◀── defines ──  infra
```

- `log` is under every layer: `log-info`, `log-warn` and `log-error` write a
  line to standard output with its time, level and category (`:koya.auth`,
  `:koya.http` and so on). It is the only layer that reaches verbose, and `main`
  sets verbose up: no colours, and its thread stopped, and waited for until it
  has ended, before the image is saved, and started again when the executable
  runs. A line names what happened and
  never a credential (see `adr/2026-11-21-the-log-never-holds-a-credential.md`).
  The access log is written through it too, so one thread writes every line.
- `domain/` depends on `koya-core` alone, and on general libraries: randomness
  and hashes, times, patterns, URLs, text encodings, locks and `access`. What a
  write makes of a content -- drafted, published, unpublished, discarded -- is
  a function there that returns the content as it then is; a use case hands
  that to the store and, for a model that keeps a history, records the event
  in it, and the store keeps what it is handed.
- `usecases/` uses `domain/` and its ports. It raises the errors in
  `domain/errors`, which say what went wrong without an HTTP status, and names
  who is making a change from `*actor*` (`usecases/actor`).
- A port is a package of generic functions; what each must do is what the spec
  of its callers requires. `infra/` adds the one method each has,
  so a use case calls `find-content` without knowing that SQLite answers it.
  A port keeps what it is given and decides nothing: a deploy's changes are
  found by the use case and handed to `save-schema` with the schema, and a key
  is made and hashed in `domain/key`, so the store sees only its hash
  (`adr/2026-09-27-a-key-is-stored-by-its-hash.md`). See
  `adr/2026-09-25-the-store-saves-what-a-use-case-decided.md`.
  `koya-server/main` is the only module that loads `infra/`, and it refuses to
  load while a port has no method. The web app is built on first use (`app`),
  not when its file loads, so nothing calls a port before infra is there.
- `web/` reads the request, calls use cases, and draws or words the result. It
  turns a domain error into a status in one place (`error-status` in
  `web/lib/http`). The auth guards bind `*actor*`. The web never reaches a port or
  `infra/` directly: where a use case has nothing to add, it re-exports the
  port's function. Exactly one use case does, the one the function belongs
  with (a space's schema is `schema`'s, its keys and webhook secret
  `keys`'s), so a page has one place to import it from; a test holds it to one.
- JSON is parsed and written at the edges alone: `web/` for requests and
  answers, `infra/` for what SQLite and archives hold (`infra/archives` makes
  and reads `space.json`), the SDK's client for what it sends and receives.
  Inside, a content's data is a plist with kebab-case keyword keys, each held
  once by every object in it, arrays are vectors, and a field's value is read
  and set with `field-value` in
  `core/schema`, which finds it by its keyword alone; `core/case` converts
  keys and values, and `core/schema-json` a schema and a deploy's changes.
  A content says which versions it has by its status, so a version with no
  values is still a version.
- Use cases hand over what they found, never JSON. A content as the delivery
  API serves it is a `delivered` (`usecases/delivery`): its data with
  media and the references asked for resolved. `web/lib/presenters` makes it, a
  media, a content of the admin API and a deploy's changes into what the wire
  carries: the names, the nulls, the URLs. A webhook carries the delivery shape
  too, so the web implements the one port that is not infra's,
  `ports/presenters`, whose `webhook-payload` the use case sends.

What only one page needs to draw -- its URLs, a badge's class, how a value
reads there -- stays in that page's file. The three routers -- the pages and
both APIs -- are the outermost part of the web: they use the rest of `web/` (and
the pages `ui/`), and nothing uses them, another route included. A URL two pages link to is in
`web/lib/urls`. See `adr/2026-09-27-routes-do-not-import-one-another.md`.

`spec/server/layers.lisp` declares the layers with
[okite](https://github.com/skyizwhite/okite) -- in `web/`, each router a layer
of its own, isolated, outside `ui/` outside the rest -- and fails when a file
imports from a layer further out or a route from another route, from a library
that belongs to another layer (`cl-dbi` outside `infra/`, `ningle` outside
`web/`), from a library it does not list at all, or from `koya-sdk`. `lack` is
the web's,
and its session middleware, `lack-middleware-session`, infra's, since the
session store infra keeps in the database speaks its protocol. `verbose` is
`log`'s and `main`'s, and `piping`, which `main` uses to reach verbose's output,
`main`'s. What no layer owns — koya-core, alexandria and the like — is
listed as usable anywhere, except koya-core's JSON and its conversions
(`core/json`, `core/case`, `core/schema-json`): of the server's layers, only the
web and infra import them, and no layer imports the `koya-core` package that
re-exports them all. `main` checks with okite,
as it loads, that every generic function of `usecases/ports/` has a method.
See `adr/2026-09-27-the-server-is-layered-and-depends-inward.md`.

## Storage

One SQLite database. The table definitions live in
`src/server/infra/db/migrations.lisp` (forward only, applied at startup); **the
current shape is [`src/server/infra/db/schema.sql`](../src/server/infra/db/schema.sql)**,
generated from them by `(koya-server:write-schema-snapshot)` — a test fails when
it is stale.

| Table | Holds |
|---|---|
| `schema_version` | which migrations have run |
| `spaces` | a space, its webhooks, its custom fields, its webhook secret and, for a copy made to sync, its origin |
| `models` | a deployed model, as the schema document's own JSON |
| `contents` | every model's contents; `status` says which versions it has, `published` and `draft` are JSON, `published_text` and `draft_text` hold the text of their string values, tags taken out, for searching rich text, and `published_slug` and `draft_slug` the value of the model's slug field, for finding a content by it |
| `content_revisions` | what each write left a content with, for a model with `history`, kept until the content is deleted, its history is cleared, or the model's `history` is taken away |
| `schema_deploys` | what each deploy changed |
| `delivery_keys` `management_keys` | keys, as SHA-256 |
| `media` | an uploaded file's metadata; the file itself is on disk |
| `webhook_deliveries` | what each webhook call answered |
| `sessions` `settings` | the admin UI's own state |

Ids are ULIDs, but a content's and a media's id is 12 lowercase letters and
digits, koya's to make (one from before is a ULID, or for a content the id it
was created with; a space imported from an archive keeps the archive's ids,
and a duplicated or synced space its source's ids). Both ids belong to their
space, so another space may hold the same one. A model's fields are not columns: they are keys in the JSON, so
changing a schema never changes a table.

The stores write SQL as text. Where a query is put together from parts — a
condition that is there or not, a list of ids, a delivery query's filters — the
parts are made with `infra/db/sql`, each carrying its values, so the text holds
only what koya wrote and every value is bound, a field's JSON path among them.

One connection, and one lock around every statement and every transaction
(`infra/db/connection`): the process, not SQLite, is what serialises access.
A transaction holds the lock for its extent, so nothing reads while a write is
under way -- an import, a duplicate or a sync of a large space is a pause for
every request. This is
the price of one process and no connection pool, and it is what lets a use
case read and then write without another request slipping in between.
Woo answers on `KOYA_WORKERS` threads (four by default), so the work around the
database runs side by side: drawing a page, encoding JSON, sending a file or
reading an upload. That work, not the lock, is most of what a large delivery
response or an admin page costs. What reads and then writes from what it read is
one transaction: logging in, which reads the two-factor count and the last
code's step, and creating a space, which first looks for one of that name.
A transaction is a SQLite savepoint, so one opened inside another can be undone
alone, and every statement is freed once it has run.

A space's schema is read from its rows once and kept in memory until a deploy
or a deletion replaces it, or a transaction rolls back (`infra/db/schema-store`):
every content delivered, every reference resolved and every label drawn asks
for a model, and parsing the models each time was most of the work of a page.

## Stack

SBCL with package-inferred systems — a file under `src/core/`, `src/sdk/` or
`src/server/` is a package — and `qlot` for dependencies.

| Layer | |
|---|---|
| HTTP | Clack / Lack; Hunchentoot in development, Woo with `KOYA_WORKERS` threads in production |
| Middlewares | lack-mw: Lack's own, and the guards combined with `mw-every` / `mw-except` |
| Router | ningle + ningle-fbr |
| Templates | hsx; ningle-actions for everything done on a page |
| Browser | Nagi (requests, swaps and a page's state), `koya.js` (what a page holds) |
| DB | cl-dbi + dbd-sqlite3 |
| JSON | jzon, with kebab/camel conversion and Lisp data conversion in `core/case` |
| Data | access, for reading and changing plists, vectors and structs |
| Client | dexador |
| Archives | zippy (a space's export and import) |
| Logging | verbose, behind `koya-server/log`; `main` alone sets it up |
| Other | ironclad, local-time, cl-dotenv, Tailwind CSS v4 (standalone) |
| Checks | okite: the ports as the server loads, the layers in the tests |
| Lint | mallet (`just lint`, and the pre-commit hook) |
| Spec | rove (`koya-spec`) |

The four apps — pages, delivery API, admin API and actions — are separate ningle
apps mounted together, so each decides its own response type. A request first
goes through what every answer needs (the deletion of a temporary file once sent,
the access log, Cache-Control, the error page and the log of the error, the body limit), then to the app
mounted at its path, which carries the middlewares it needs: CORS and a guard
for the delivery API, a guard for the admin API, the session for the actions and
the pages; the assets and the media need none.
A GET to the two APIs, the actions or the pages that finds nothing at a path
ending in a slash is sent with a 301 to the path without it, the query kept; a
request the guard refuses is refused first.
The two APIs, the actions and the pages are each guarded where they are mounted
(`*mw-delivery-auth*`, `*mw-admin-auth*`, `*mw-actions-auth*`, `*mw-pages-auth*`),
so a route added later is covered without checking for itself. A page asked for
without the owner's session is a redirect to the login page, which comes back to
it; so is a path that is no page. The delivery API is mounted behind
`*mw-delivery-cors*`, which answers any origin; nothing else is. Woo
reads a whole request body before any of this sees it, and is held to 21 MB: past
that it answers 413 in plain text itself.

A page route answers GET and draws a page; everything done on it is an action
(`defaction`), defined beside the page that calls it, or with the `ui/`
component that cannot work without it (the media picker, Log out). The actions middleware lets
through requests from the admin UI only (`n-request`, which Nagi sends), from the
owner's session and this origin, and answers a request that has lost its session with
a toast linking to the login page in a new tab, so the page and what was typed in it
stay. An action answers each part of the page it changed, under that part's id,
the toast (`#toast`) among them, with its status; a refusal answers the toast alone, and
a result on another page sends the browser there with the `n-redirect` header,
with the toast in the session. An editor with unsaved changes asks before the page
is left, so a move the server sends asks too, unless the element that asked says it
needs no asking with `n-on-fetchredirect="koya.leave()"`: the editor moving on after
its own write, and Log out, which asks (`koya.mayLeave`) before it ends the session
rather than after. The toast for a lost session closes
any open dialog, which would otherwise hide it. A path declared with `public-path` (`web/lib/auth`)
needs no session: the login page and its action. `/assets/` and
`/media/` are served outside the session and the guards, so the login page is
drawn with the assets and no file fetched reads the session.

In the browser, an element asks for an action with Nagi's `$get` or `$post` in one of
its `n-on-*` attributes, written by `web/lib/binds`, and Nagi swaps each element of the
answer in where the element of its id is, a refused answer too; what it cannot draw,
`koya.js` puts in the toast. A list's URL follows it with the `n-replace-url` header.
A form is sent as the browser would send it, files included, and a list with its name
once for each value; the actions read a value joined with commas as a list too. A part
of a page that holds state in the browser is a Nagi scope made by a factory in
`assets/js/koya.js` (`n-scope="koya.bulk($el)"`), and its elements bind with
`n-bind-*` and `n-on-*`. See
`adr/2026-11-27-nagi-is-taken-as-it-is-released.md`,
`adr/2026-11-27-a-part-of-a-page-that-holds-state-is-a-scope.md`,
`adr/2026-11-27-the-page-itself-is-no-scope.md`,
`adr/2026-11-27-binds-writes-what-a-handler-runs.md`,
`adr/2026-11-21-a-scope-adds-elements-the-server-drew.md`,
`adr/2026-11-27-an-element-asks-with-get-and-post-written-on-it.md` and
`adr/2026-11-27-what-an-answer-cannot-draw-is-a-toast.md`.

A space's archive moves whatever its size. The export writes it to a file under
`archives/` beside the database and sends it from there; the page marks the
answer with `+temporary-file-header+`, and `*mw-temporary-file*` deletes
the file once the server has it. The import dialog uploads the zip in pieces to
three actions, which add each to the end of a file there and then import it in
one transaction. Images chosen together are sent one to a request, by
`koya.uploader` in `koya.js`, so a request body stays within one image however
many are chosen (`adr/2026-11-27-the-admin-ui-sends-each-image-on-its-own.md`). Searching, filtering, sorting and
paging a list are actions as well, whose answers replace the page's URL so it still
carries that state for its GET to draw. See
`adr/2026-10-01-pages-answer-get-and-every-change-is-an-action.md` and
`adr/2026-11-27-lists-are-read-in-place-and-the-url-follows.md`.

## Running it

One Docker image plus a volume for the SQLite file and the media directory,
published to `ghcr.io/skyizwhite/koya` by the Image workflow. The Dockerfile builds in one stage and runs in another: the build loads
`koya-server` and saves it with `(koya-server:save-executable)`, and the runtime
image holds that executable, `assets/` and the C libraries it opens — no
Quicklisp, sources or compiler. Migrations apply themselves at startup. The
executable's heap is fixed when it is saved, at 2048 MB, since it reads no
runtime options when it starts; no size of space needs more, as archives move
through files one media file at a time.

Environment: `KOYA_SECRET`, `KOYA_DB_PATH`, `KOYA_MEDIA_DIR`, `KOYA_BASE_URL`,
`KOYA_PORT`, `KOYA_WORKERS` and `KOYA_ENV`. A `KOYA_SECRET` under 32 characters
turns logging in off, and the server says so when it starts. A missing or
malformed `KOYA_BASE_URL`, a `KOYA_PORT` that is not a port number, or a
`KOYA_WORKERS` that is not a whole number of 1 or more, stops it before it
starts: `main` exits 1 with a line naming each, and `start` signals
`setting-error`. `GET /health` is answered ahead of
everything else, so it opens no session and leaves no line in the access log: it
reads a table and answers `{"status": "ok"}`, or 503 `unavailable` when the
database cannot be read.

The image stops the server with SIGQUIT, on which Woo lets its workers finish
and close the store; on SIGTERM or SIGINT it kills them, which can leave the
process hung under load.

Backups are the volume's; a space's Export is the portable copy of one space.
Assets and media are served `immutable` (their URLs carry a version, and a media
id is never reused); everything else is `no-store`.
