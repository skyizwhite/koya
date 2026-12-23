# The Common Lisp SDK

For a site written in Common Lisp, this repository's `koya-sdk` system is to it
what [koya-ts-sdk](https://github.com/skyizwhite/koya-ts-sdk) is to a TypeScript
site. It holds three things:

- a **schema DSL** — `defmodel`, `defcustomfield`, `defwebhooks`, `webhook` —
  that defines the space's models as code in the site's own repository;
- **`plan` / `deploy` / `pull`**, which compare that schema with the one the
  server stores and push it across;
- an **HTTP client** for reading published content, managing content, keys and
  media.

Everything is meant to be called from the REPL or from the site's own code; there
is no CLI. What the calls do on the server — queries, what comes back, errors,
webhooks — is in [openapi.yaml](openapi.yaml) and
[webhooks.md](webhooks.md).

- [Installing](#installing)
- [Configuration](#configuration)
- [Defining the schema](#defining-the-schema)
- [Field types and options](#field-types-and-options)
- [Webhooks](#webhooks)
- [Renaming a model or a field](#renaming-a-model-or-a-field)
- [Deploying the schema](#deploying-the-schema)
- [Reading content](#reading-content)
- [Managing content](#managing-content)
- [Delivery keys and the webhook secret](#delivery-keys-and-the-webhook-secret)
- [Media](#media)
- [Errors](#errors)
- [Lisp and JSON](#lisp-and-json)
- [The HTTP API underneath](#the-http-api-underneath)
- [License](#license)

## Installing

koya is not in Quicklisp; depend on the repository with qlot. In the site's
`qlfile`:

```
git koya https://github.com/skyizwhite/koya.git
```

then `qlot install` (and `qlot update koya` to pick up later changes). Add
`koya-sdk` to the site's `.asd` `:depends-on`, and `(ql:quickload :koya-sdk)` in
the REPL.

All symbols below live in the `koya-sdk` package, and it exports nothing else.
Each one has a docstring, so `describe` shows it at the REPL, but the readers of
`koya-error` and `koya-unreachable`, which their conditions' docstrings
describe. The server (`koya-server`) is a separate system; a site never loads
it.

## Configuration

```lisp
(koya-sdk:configure :base-url "https://cms.example.com"
                    :management-key "koya_mgmt_..."  ; schema, content and media calls
                    :delivery-key "koya_..."  ; reading published content
                    :space    "website")   ; the space every call works in
```

Each setting is a special variable with an environment-variable fallback, read at
call time:

| Variable | Environment | Used by |
|---|---|---|
| `koya-sdk:*base-url*` | `KOYA_URL` | everything |
| `koya-sdk:*management-key*` | `KOYA_MANAGEMENT_KEY` | `me`, `plan`, `deploy`, `pull`, content/keys/media management |
| `koya-sdk:*delivery-key*` | `KOYA_DELIVERY_KEY` | `get-list`, `get-list-content`, `get-list-content-by-slug`, `get-object` |
| `koya-sdk:*space*` | `KOYA_SPACE` | the default for every `:space` argument |

**The space is made in the admin UI first**, and both keys are then made on its
*Keys* page. A management key belongs to that one space and reaches nothing else,
so a site's `.env` cannot touch another site's content; the owner secret
(`KOYA_SECRET`) only logs into the admin UI and is not accepted here. Note that
the server's own public URL is `KOYA_BASE_URL`; the client reads `KOYA_URL`, so
both can sit in one `.env` without colliding. A missing setting, or a server URL
that is not `http://` or `https://` and a host, signals an error naming what to
set. Calls that take `:space` accept a symbol or
a string and downcase it, and default to `koya-sdk:*space*`.

```lisp
(koya-sdk:me)   ; => (:space "website" :version "1.2.0")
```

`me` gives the space the management key belongs to and the version of the
server, which confirms both settings before anything else is called.

## Defining the schema

A project defines the models of one space, so no definition names the space —
`koya-sdk:*space*` says which one a deploy goes to. Definitions are collected in
an in-memory registry; re-evaluating a form replaces the previous definition of
the same name, so the schema can be edited live from the REPL.

```lisp
;; every model of the space, on every event but submit; :only and :on narrow one -- see Webhooks below
(defwebhooks (webhook "revalidate" "https://example.com/api/revalidate")
             (webhook "preview-build" "https://preview.example/hook" :only 'blog))

(defmodel blog (:kind :list
                :label       title
                :history     t
                :public-url  "https://example.com/blog/{CONTENT_SLUG}"
                :preview-url "https://example.com/blog/{CONTENT_SLUG}?draft-key={DRAFT_KEY}")
  (title   :text :required t)
  (slug    :slug :required t)
  (cover   :media)
  (content :richtext)
  (tags    :reference :model tag :many t)
  (meta    :custom :custom-field seo))

(defcustomfield seo
  (title :text :max-length 60)
  (image :media :help "1200x630"))

(defmodel tag (:kind :list)
  (name :text :required t))

(defmodel about (:kind :object)
  (body :richtext))
```

- **`(defwebhooks &rest webhooks)`** — each form is evaluated and must produce a
  `(webhook label url &key only on)`. Re-evaluating replaces the whole list.
- **`(defmodel name (&key kind preview-url public-url label was history statuses) &body fields)`** —
  `:kind` is required and is `:list` (many contents), `:object` (exactly one) or
  `:inquiry` (what a site's form sends, see
  [schema.md](schema.md#inquiry-model)); the SDK has no call to send an
  inquiry, which a site's server does with an inquiry key
  ([openapi.yaml](openapi.yaml)).
  The URL templates are evaluated; each field form `(name type . options)` is
  taken literally. A model carries no webhooks: they all live in `defwebhooks`.
  `:statuses`, an `:inquiry` model's and taken literally, lists its statuses,
  each a string or a list of the string and `:archived` or `:was`, as in
  `(defmodel contact (:kind :inquiry :statuses ("New" ("Closed" :archived t))) …)`.
  A field of an `:inquiry` model takes `:internal t` to be the owner's to fill in
  on the admin UI, as `(assignee :select :options ("Sato" "Suzuki") :internal t)`.
- **`(defcustomfield name &body fields)`** — a set of fields a model uses as one
  field of type `:custom`, its value an object of these fields, or as the rows of
  a `:repeater`. The fields are written as in `defmodel`, but none is a `:slug`,
  a `:custom` or a `:repeater`, nor `:unique`, `:internal` or `:was`, and none is named
  `fieldId`. Its name follows the field rule below.
- **`:was`**, on the model or on a field, names what it used to be called, so
  that a deploy renames it instead of dropping it — see
  [Renaming a model or a field](#renaming-a-model-or-a-field).
- **`:preview-url` / `:public-url`** are templates for the editor's two links.
  They start with `http://` or `https://`, and `{CONTENT_ID}`, `{CONTENT_SLUG}`
  and `{DRAFT_KEY}` are substituted, `{DRAFT_KEY}` by nothing in `:public-url`. `{CONTENT_SLUG}` is the model's `:slug`
  field, the published value in `:public-url` and the draft's in
  `:preview-url`; a template using it needs the model to have one, and the link
  is not shown while it is blank.
- **`:label`** names the `:text` or `:slug` field whose value the admin UI shows
  for a content — in the list's reference previews, the reference cards and
  picker, and the history. It is taken literally, like a field name (`:label title`).
  Without it, or while the field is blank, a content is shown by its id, or an
  `:object` model's by the model's name in the lists of what uses a media file
  and what refers to a content; no field is guessed at. It cannot name a field
  inside a custom field.
- **`:history t`** keeps every write to the model's contents, for the admin UI's
  history and its restore. Without it no history is kept, and the admin UI has
  none for the model's contents. Taking it away from a deployed model deletes
  that model's history, which is destructive.

Naming rules, checked as the schema is built:

| Name | Shape | Notes |
|---|---|---|
| model | `^[a-z][a-z0-9-]*$` | it appears in URLs |
| field | `^[a-z][a-zA-Z0-9]*$` | a kebab-case symbol is camelised: `(published-at :datetime)` becomes `publishedAt`; a symbol that would not come back as itself, such as `item-2` (it becomes `item2`, read back as `:item2`), is refused, here and wherever a name is given as a symbol |

`id`, `createdAt`, `updatedAt`, `publishedAt` and `revisedAt` are system fields
that every content already has; declaring one is an error.

Other helpers: `(koya-sdk:current-schema)` returns the validated schema built so
far, models and custom fields, `(koya-sdk:clear-schema)` empties the registry, and
`(koya-sdk:find-model name)` looks a definition up.

## Field types and options

| Type | Options | Stored as |
|---|---|---|
| `:text` | `:required` `:max-length` `:pattern` `:unique` | string |
| `:textarea` | `:required` `:max-length` | string |
| `:richtext` | `:required` | HTML string |
| `:number` | `:required` `:min` `:max` `:integer` | number |
| `:boolean` | `:required` `:default` | true / false |
| `:date` | `:required` | `"YYYY-MM-DD"` |
| `:datetime` | `:required` | ISO 8601 with a zone, e.g. `"2026-09-20T10:00:00.000Z"`, kept to the minute in UTC |
| `:select` | `:required` `:options` `:many` | one of `:options`, or an array of them |
| `:media` | `:required` `:many` | media id, or an array of them with `:many` (expanded to objects by the delivery API) |
| `:reference` | `:required` `:model` `:many` | content id (embeddable with `include`) |
| `:slug` | `:required` `:pattern` | lowercase-hyphen string, unique within the model; a list model has one at most, an object or inquiry model none, which the server checks when the schema is planned or deployed |
| `:custom` | `:required` `:custom-field` | an object of the custom field's fields |
| `:repeater` | `:required` `:custom-fields` | an array of rows, each naming its custom field in `fieldId` beside that custom field's fields |

- Every type also takes `:was`, which names the field this one was renamed from —
  see [Renaming a model or a field](#renaming-a-model-or-a-field).
- A field of an `:inquiry` model also takes `:internal t`, for the owner to fill
  in on the admin UI; see `defmodel` above.
- Every type also takes `:help`, a non-empty string the editor shows under the
  field's name to say what it expects, e.g. `(cover :media :help "1200x630")`.
  Changing it changes nothing stored.
- `:options` takes strings, kept as written, or symbols, which are downcased;
  `:model` and `:custom-field` take a symbol or a string too.
- `:model` names another model of the same space; `:custom-field` names a
  `defcustomfield`. Both are checked against the whole schema, so a typo fails
  before anything is sent.
- `:custom-fields` is a non-empty list of `defcustomfield` names, without
  duplicates, taken literally and camelised like field names:
  `(blocks :repeater :custom-fields (heading body))`. A `:repeater` sits only in
  a `defmodel`.
- `:default t` on a `:boolean` sets the field to true on a new content that
  leaves it out (the editor starts with the box checked); `nil`, which is sent
  as `null`, gets no default, so the field is false.

What each type stores, what counts as blank, and how every option is enforced
(`:unique` across drafts and published data, `:pattern` as a Perl-style regular expression,
…) is specified in
[schema.md, "Content values"](schema.md#content-values).

## Webhooks

```lisp
(defwebhooks
  (webhook "revalidate" "https://example.com/api/revalidate")
  (webhook "preview-build" "https://preview.example/hook" :only 'blog)
  (webhook "reindex" "https://search.example/hook" :only '(blog tag) :on '(:publish :unpublish :delete))
  (webhook "inbox" "https://example.com/api/inquiry" :on :submit))
```

Every webhook belongs to the space and fires for **every model**. `:only` narrows
one to a model, or to a list of them; it takes symbols or strings, and each name
must be a model of the schema, so a typo fails before anything is sent. A webhook
without `:only` also covers models added later. Labels must be unique.

Every webhook is sent every event of the models it covers — `publish`,
`unpublish`, `delete`, `draft`, `discard` and `deploy` — or only those its `:on`
names, as keywords or strings. `submit`, an inquiry received, is sent only to a
webhook whose `:on` names it. Each is sent with the space's webhook secret in `X-KOYA-WEBHOOK-KEY`, which
`(koya-sdk:webhook-secret)` returns. The payload and when each event fires are
in [webhooks.md](webhooks.md).

## Renaming a model or a field

Everything is matched by name, so renaming one in `defmodel` reads as a removal
and an addition: the model's contents, or the field's values, go with it. `:was`
says it is the same thing under a new name:

```lisp
(defmodel article (:kind :list :was post)   ; was (defmodel post ...)
  (title    :text :required t)
  (subtitle :text :was lede))               ; was (lede :text)
```

The deploy renames it and keeps its contents, and the field's values, under the
new name. Nothing is lost, so a rename is not destructive and needs no
`:force`; changing the type at the same time still is, and tightening the options
is checked against the stored content.

`:was` is an instruction to the deploy, not part of the schema: the server stores
the new name alone, so `pull` never brings one back. Leaving it in the source is
harmless, and so is deleting it — but only once **every space this schema goes
to** has had the rename. A space still at the old shape reads the version without
`:was` as a removal and an addition, and forcing that through takes its contents
with it.

What `:was` names must be something else: not the field or model itself, not a
system field, and not another field or model the schema still declares. The full
rules are in [schema.md, "Renames"](schema.md#renames). An `:inquiry` model's
status is renamed the same way, `("Replied" :was "Answered")` in its
`:statuses`, and carries the inquiries at it to the new name.

## Deploying the schema

```lisp
(koya-sdk:plan)                ; the changes a deploy would apply; prints and returns them
(koya-sdk:deploy)              ; apply them
(koya-sdk:deploy :force t)     ; apply without asking about destructive changes
(koya-sdk:pull)                ; the schema the server currently stores, as a schema object
```

All three work on `koya-sdk:*space*`, or on the `:space` given to them. **The
space must already exist**: it is made in the admin UI, and a deploy is refused
with `403 forbidden` rather than quietly making one: a management key reaches its
own space and nothing else, so a typo in `KOYA_SPACE` cannot grow a second, empty
space.

`pull` leaves out a key or a field option this SDK does not know, so deploying
that schema back takes it away; a field type it does not know makes `pull`
signal an error. The server refuses a key or a field option it does not know in
a schema `plan` or `deploy` sends.

Both `plan` and `deploy` take `:schema` (defaulting to `(current-schema)`) and
`:stream`; `deploy` also takes `:confirm` (default `t`). When a deploy would
change something destructive the server refuses it; `deploy` then prints the
changes, marked with `!`, and asks — answering no returns `nil` and changes
nothing. With `:confirm nil` and no `:force` it gives up the same way, without
asking, so a script never applies a destructive change by accident.

Destructive means a change that can hide or invalidate content already stored:
removing a model or field, changing a kind or a field type (for a reference,
the model it points at; for a `:custom` field, the custom field it uses),
dropping a custom field from a repeater's `:custom-fields`, turning a field
`:internal` or back, or taking `:history` away from a model, which deletes its
history. Deleting the space
itself is not among them — that is done in the admin UI, with its own
confirmation. The exact list, and the shape of each change, is in
[schema.md, "Changes"](schema.md#changes). A rename declared with `:was` carries
existing content through, and removing a field or changing its type, its
target model or its custom field takes its values out of every published
object, draft and revision (inside a custom field or a repeater's rows too),
and a custom field dropped from a repeater takes its rows out of every
revision; changing a model's kind deletes its contents and their history, or
its inquiries, as removing it would.

Tightening a field's options, or adding a `:required` field to a model that has
contents, is not destructive (except dropping a custom field from a repeater, as
above) but is checked: `plan` lists under the change every
content whose stored value does not fit, and `deploy` is refused with
`contents_do_not_fit`, `:force` or not, until they are changed to fit. An
inquiry model's inquiries are kept as they were sent and not checked so, a
`:required` field added included, but its `:internal` fields are; a status taken away while an inquiry is at it is
refused the same way. Turning a field `:internal`, or back, removes its values
and is destructive. A schema with an inquiry model is refused, by `plan` and
`deploy` alike, with `two_factor_required` while two-factor login is off on the
admin UI's Settings page.

Every deploy that changed something is recorded — what it changed, and the label
of the management key that sent it — and is read afterwards on the space's Schema Deploys page in the admin UI.

## Reading content

These need a delivery key and return published data only. A `:list` model is a
list of list contents; an `:object` model's one content is its object.

```lisp
(koya-sdk:get-list 'blog)
(koya-sdk:get-list 'blog :query '(:limit 10 :orders "-publishedAt" :fields "title"))
(koya-sdk:get-list 'blog :query '(:include "tags"))                  ; embed referenced contents
(koya-sdk:get-list-content 'blog "k3x9m2qa7t0b")
(koya-sdk:get-list-content 'blog "k3x9m2qa7t0b" :query '(:draft-key "…"))    ; preview a draft
(koya-sdk:get-list-content-by-slug 'blog "hello-world")
(koya-sdk:get-list-content-by-slug 'blog "hello-again" :query '(:draft-key "…")) ; by its draft's slug
(koya-sdk:get-object 'about)
```

Each takes `:space` to override the default. `get-list` returns a plist:

```lisp
(:contents ((:id "k3x9m2qa7t0b" :title "…" :tags ("p8f2w6zc1n4d") :published-at "2026-09-20T…Z" …) …)
 :total-count 42 :offset 0 :limit 10)
```

`get-list-content`, `get-list-content-by-slug` and `get-object` return the
content plist itself.

`get-list-content-by-slug` finds a content by the value of its model's slug
field: the published one, or the draft's with that content's `:draft-key`. A
model without exactly one slug field finds nothing, and neither does a slug two
contents share.

### Query options

The query parameters are the delivery API's, described in
[openapi.yaml](openapi.yaml); here is how to spell them.

`:query` is a kebab-case plist; keys are camelised and list values joined with
commas, so `:include '("tags" "author.team")` and `:include "tags,author.team"`
are the same.

| Key | Meaning |
|---|---|
| `:limit` | default 10, values above 100 are clamped to 100 |
| `:offset` | default 0 |
| `:orders` | comma-separated field names, `-` for descending; default newest published first. Only `text`, `slug`, `number`, `boolean`, `date` and `datetime` fields and the system fields sort |
| `:fields` | fields to keep in each content; the system fields are always kept |
| `:filters` | see below |
| `:q` | search the text fields, as the delivery API's `q` |
| `:include` | reference fields to embed |
| `:draft-key` | with `get-list-content`, `get-list-content-by-slug` or `get-object`, serves that content's draft |

`:filters` takes the delivery API's filter syntax as a string:

```lisp
(koya-sdk:get-list 'blog :query '(:filters "title[contains]lisp[and]publishedAt[exists]"))
```

### What comes back

The content objects of [openapi.yaml](openapi.yaml), as
plists (see [Lisp and JSON](#lisp-and-json)): references are ids unless
`:include`d, `:media` fields are expanded, and `:published-at` / `:revised-at`
are `nil` while a content is not published.

## Managing content

These use the management key and see drafts as well. Their names start with
`admin-`.

```lisp
(koya-sdk:admin-get-list 'blog :query '(:limit 100))   ; every list content, drafts included
(koya-sdk:admin-get-list-content 'blog "k3x9m2qa7t0b")
(koya-sdk:admin-get-list-content-by-slug 'blog "hello-world")   ; by its published or draft slug
(koya-sdk:admin-create-list-content 'blog '(:title "Hello" :content "<p>…</p>"))   ; as a draft
(koya-sdk:admin-create-list-content 'blog '(:title "Hello") :publish t)
(koya-sdk:admin-update-list-content 'blog "k3x9m2qa7t0b" '(:title "New title"))            ; save a draft
(koya-sdk:admin-publish-list-content 'blog "k3x9m2qa7t0b")                                 ; publish the draft
(koya-sdk:admin-publish-list-content 'blog "k3x9m2qa7t0b" :data '(:title "…") :published-at "2026-09-20T10:00:00.000Z")
(koya-sdk:admin-unpublish-list-content 'blog "k3x9m2qa7t0b")
(koya-sdk:admin-discard-list-content-draft 'blog "k3x9m2qa7t0b")
(koya-sdk:admin-delete-list-content 'blog "k3x9m2qa7t0b")
(koya-sdk:admin-list-content-draft-key 'blog "k3x9m2qa7t0b")   ; for a preview URL
```

An object is reached through its model, with no id:

```lisp
(koya-sdk:admin-get-object 'about)
(koya-sdk:admin-update-object 'about '(:body "<p>…</p>"))   ; save a draft; the first one makes the object
(koya-sdk:admin-publish-object 'about)
(koya-sdk:admin-publish-object 'about :data '(:body "…"))
(koya-sdk:admin-unpublish-object 'about)
(koya-sdk:admin-discard-object-draft 'about)
(koya-sdk:admin-object-draft-key 'about)
```

- `admin-get-list` returns `(:contents (…) :total-count n :offset n :limit n)` where
  each content is `(:id … :status … :published {…} :draft {…} :draft-key … :created-at …)`.
  `status` is `"draft"`, `"published"` or `"published+draft"`.
- `admin-update-list-content` and `admin-update-object` **merge** the plist onto
  the current draft (or the published data when there is none); a key whose
  value is `nil` is removed. Publishing with `:data` replaces the data outright.
- `admin-create-list-content` also takes `:created-at`, `:updated-at`, `:published-at`
  and `:revised-at`, for an import from another CMS that keeps its dates. The
  server makes the id: 12 lowercase letters and digits.
- An `:object` model's object is made by its first `admin-update-object`, or an
  `admin-publish-object` with `:data`; `admin-create-list-content` answers 404
  for it, as do the other functions that take an id. It has no delete: it goes
  with its model.
- Saving a draft keeps the content's draft key, so a preview link lasts until
  the draft is published or discarded.
- What a content's `status` cannot do is refused with a 409 and changes nothing:
  unpublishing needs a published content (`not_published`), and discarding a
  draft a published content with a draft (`not_published`, `no_draft`).
  Each operation's refusals are in [openapi.yaml](openapi.yaml).
- A content other contents refer to cannot be unpublished or deleted
  (`409 in_use`).

## Delivery keys and the webhook secret

```lisp
(koya-sdk:create-delivery-key :label "production site")  ; => (values "koya_…" "01J…"), shown once
(koya-sdk:list-delivery-keys)                            ; ((:id … :label … :created-at …) …)
(koya-sdk:delete-delivery-key "01J…")
(koya-sdk:webhook-secret)                            ; the X-KOYA-WEBHOOK-KEY of the space
```

A key is shown only when it is made and cannot be read back later — if one is
lost, delete it and create another. A key is valid for its space alone.

## Media

```lisp
(koya-sdk:upload-media #p"cover.png" :alt "Cover")
;; => (:id "m7c4v1rb8e2s" :url "https://cms.example.com/media/website/m7c4v1rb8e2s.png" :filename "cover.png"
;;     :mime "image/png" :size 12345 :width 1200 :height 630 :alt "Cover" :created-at "…")
(koya-sdk:list-media :search "cover" :limit 60 :offset 0)   ; (:media (…) :total-count n :offset n :limit n)
(koya-sdk:get-media "m7c4v1rb8e2s")                         ; adds :references — how many contents use it
(koya-sdk:update-media "m7c4v1rb8e2s" :alt "New alt text")
(koya-sdk:delete-media "m7c4v1rb8e2s")
```

PNG, JPEG, GIF and WebP up to 20 MB each, whatever the file's name says.
`delete-media` refuses (409 `in_use`) while any content still uses the file, as
a `:media` value or inside rich text — `get-media`'s `:references` is that count.
Remove it from those contents first.

## Errors

Any answer but a 2xx signals `koya-sdk:koya-error`, with readers
`koya-error-status`, `koya-error-code`, `koya-error-message` and
`koya-error-details`. An answer that is not koya's, such as a proxy's `502`, has
the code `"http_error"` and the message `"HTTP <status>"`, and so does a 2xx
whose body is not JSON.

A call that gets no answer at all — the connection is refused or closed, the
host is not found, TLS fails, the answer times out, or what comes back is not
HTTP — signals `koya-sdk:koya-unreachable` instead, whose
`koya-unreachable-cause` is the condition underneath.

The status and code of every error each endpoint can return are listed in
[openapi.yaml](openapi.yaml). Two carry `details`: `422 validation_failed`, where
it is a list of `(:field … :code … :message …)` plists (codes in
[schema.md](schema.md#content-values)), and `409 destructive_changes` and
`409 contents_do_not_fit` from `deploy`, where it is the list of changes, each
with its `:misfits`. A `500` only carries the underlying
message when the server runs with `KOYA_ENV=dev`.

```lisp
(handler-case (koya-sdk:admin-create-list-content 'blog '(:title ""))
  (koya-sdk:koya-error (e)
    (when (= (koya-sdk:koya-error-status e) 422)
      (dolist (problem (koya-sdk:koya-error-details e))
        (format t "~a: ~a~%" (getf problem :field) (getf problem :message))))))
```

## Lisp and JSON

Arguments are converted to JSON and responses back to Lisp by the same rules:

| Lisp | JSON |
|---|---|
| plist starting with a keyword | object with camelCase keys |
| list or vector | array |
| `#()` | empty array |
| `t` | `true` |
| `nil` | `null` |
| string, number | as they are |

and coming back, an object becomes a kebab-case keyword plist, an array a list and
`null` `nil`. So `(getf item :published-at)` is `nil` for a draft, and
`:tags '("k3x9m2qa7t0b" "p8f2w6zc1n4d")` is an array of ids. A key turns each
capital into `-` and its lowercase letter and back, so every camelCase key, as
every key koya sends is, comes back as it was: `publishedAt` is `:published-at`
and `pageURL` is `:page-u-r-l`. A keyword that would not come back as itself,
such as `:item-2`, is refused, and so is a key that would not, such as
`blog-post`.

There is no Lisp spelling for JSON `false`: the server treats `null` and `false`
alike for booleans, so `nil` means "off". On `admin-update-list-content` and
`admin-update-object`, which merge, `nil` removes the key instead — send the
whole data when publishing with `:data …` when a value must be written rather
than dropped.

Timestamps are ISO 8601 in UTC with milliseconds, e.g.
`"2026-09-20T05:04:03.123Z"`. `koya-sdk:now-iso`, `koya-sdk:format-iso` and
`koya-sdk:parse-iso` are exported for building them.

## The HTTP API underneath

What the functions above ask of the server goes through its JSON APIs:
[openapi.yaml](openapi.yaml) specifies them (endpoints, parameters, response
shapes, error codes), [webhooks.md](webhooks.md) what a webhook is sent, and
[schema.md](schema.md) the schema
document `deploy` sends. `(koya-sdk:pull)` is the easiest way to see a real
schema document.

## License

The SDK and the core it uses — `koya-sdk.asd`, `koya-core.asd`, `src/sdk/` and
`src/core/` — are under the [MIT License](../LICENSE-MIT), so a site that declares
its schema and reads its content with them is not bound by the server's AGPL.
