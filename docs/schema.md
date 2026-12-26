# The schema format

A koya schema is the JSON document that `koya deploy` sends to `PUT
/admin/api/v1/{space}/schema` and that `GET /admin/api/v1/{space}/schema`
returns. It describes **one space**: the space itself is made in the admin UI
and named by the URL, so the document carries neither its name nor anything
else about it. It decides the admin UI's forms, the shape of the delivery API's
answers and what content is accepted. This page specifies
that document, version `koyaSchema: 1`. In a TypeScript site it is what
`defineSchema` in `koya.config.ts` holds, typed field by field — see
[koya-ts-sdk](https://github.com/skyizwhite/koya-ts-sdk); the endpoints are in
[openapi.yaml](openapi.yaml).

Keys are camelCase, and a key this page does not name, wherever it is, is
refused. Names are checked with the rules below; a document that breaks any of
them is rejected whole with `400 invalid_schema` and a message naming the
problem.

- [Document](#document)
- [Webhook](#webhook)
- [Model](#model)
- [Inquiry model](#inquiry-model)
- [Field](#field)
- [Custom field](#custom-field)
- [Renames](#renames)
- [Content values](#content-values)
- [Changes](#changes)
- [Example](#example)

## Document

```
{
  "koyaSchema": 1,
  "webhooks": [ …webhook… ],
  "models": [ …model… ],
  "customFields": [ …custom field… ]
}
```

| Key | Type | Rules |
|---|---|---|
| `koyaSchema` | integer | must be `1` |
| `webhooks` | array of [webhook](#webhook) | optional; labels unique |
| `models` | array of [model](#model) | optional; names unique |
| `customFields` | array of [custom field](#custom-field) | optional; names unique; omitted from the output when empty |

The `models` order is the order the admin UI shows, until the owner reorders the
models there. From then on a deploy leaves the owner's order as it is, and a
model it adds goes last. A deploy to a space the
management key does not belong to, one that does not exist included, is refused
with `403 forbidden`; it never makes one.

## Webhook

```json
{
  "label": "revalidate",
  "url": "https://example.com/api/revalidate",
  "only": ["blog", "about"],
  "on": ["publish", "unpublish", "delete"],
  "fields": { "blog": ["title", "slug"] }
}
```

| Key | Type | Rules |
|---|---|---|
| `label` | string | non-empty; defaults to `url` when absent on input |
| `url` | string | starts with `http://` or `https://`; receives the POST |
| `only` | string, or array of string | optional; model names, each one a model of this schema, no duplicates; a single name is taken as an array of one |
| `on` | string, or array of string | optional; event names (`publish`, `unpublish`, `delete`, `draft`, `discard`, `deploy`, `submit`), no duplicates; a single name is taken as an array of one |
| `fields` | object of model name to string, or array of string | optional; each key a model of this schema, each value the names of its fields, none of them `internal`, no duplicates; a single name is taken as an array of one |

Every webhook belongs to the space and fires for **every model**, unless `only`
narrows it to the models it names. Absent, empty or missing `only` means every
model, including models added later.

A webhook is sent the events `on` names, of the models it covers, and the
payload names the event. Absent or empty, `on` means every event but `submit`:
`submit`, an inquiry received, carries what a visitor wrote, and is sent only to
a webhook whose `on` names it.
The payload is described in [webhooks.md](webhooks.md).

`fields` names, for a model, the fields the payload carries of it; the model's
other fields are left out. A model `fields` does not name is sent with every
field. A content's `id` and times, and an inquiry's `id`, `status` and
`createdAt`, are sent always, and are all that is sent of a model given an empty
array. A field is named whole: a custom field with everything inside it, and a
reference with the content it points to. `fields` does not change which events a
webhook is sent: a write that changes only fields left out is sent too.

A deploy that removes or renames a field `fields` still names by its old name is
refused, as one that leaves `only` naming a model that is gone is.

Where a webhook is sent is checked each time, on the addresses its host resolves
to:

- A link-local, multicast, unspecified or reserved address — such as a cloud's
  metadata address, `169.254.169.254` — is never sent to, nor are the metadata
  addresses outside those ranges (`100.100.100.200`, `168.63.129.16`,
  `fd00:ec2::254`); the call is logged as one that never arrived. An IPv4
  address carried in IPv6 (`::ffff:0:0/96`, NAT64 `64:ff9b::/96` and
  `64:ff9b:1::/48`, 6to4 `2002::/16`) is judged as itself.
- A loopback or private address (`127.0.0.0/8`, `10.0.0.0/8`, `172.16.0.0/12`,
  `192.168.0.0/16`, `100.64.0.0/10`, `::1`, `fc00::/7`), such as a site's
  container beside the server, is sent to, and only the status of its answer is
  kept, not the body.
- A redirect is not followed: the admin UI shows it as a failed call, with the
  address it pointed to, if it gave one (except from a loopback or private
  address), so the webhook's URL can be changed to go there.

## Model

```
{
  "name": "blog",
  "kind": "list",
  "previewUrl": "https://example.com/blog/{CONTENT_SLUG}?draft-key={DRAFT_KEY}",
  "publicUrl": "https://example.com/blog/{CONTENT_SLUG}",
  "label": "title",
  "history": true,
  "fields": [ …field… ]
}
```

| Key | Type | Rules |
|---|---|---|
| `name` | string | `^[a-z][a-z0-9-]*$` |
| `kind` | string | `list` (any number of contents), `object` (exactly one) or `inquiry` (what a site's form sends, see [Inquiry model](#inquiry-model)) |
| `fields` | array of [field](#field) | optional; names unique within the model |
| `previewUrl` | string | optional; template for the editor's *Preview draft* link, starting with `http://` or `https://` |
| `publicUrl` | string | optional; template for the editor's *Published page* link, starting with `http://` or `https://` |
| `label` | string | optional; a `text` or `slug` field of this model (not one inside a custom field), whose value the admin UI shows for a content, as in the reference previews, cards and picker and in the history, and whose column its lists show right after the status. Without it, or while the field is blank, a content is shown by its id, or an `object` model's by the model's name alone in the lists of what uses a media file and what refers to a content |
| `history` | boolean | optional; `true` keeps every write to the model's contents as a revision, for the admin UI's history. Without it, or `false`, no revision is kept and the admin UI has no history for its contents |
| `was` | string | optional; the name this model had, see [Renames](#renames) |
| `statuses` | array of [status](#inquiry-model) | an `inquiry` model's, and only its |

The URL templates substitute `{CONTENT_ID}`, `{CONTENT_SLUG}` and
`{DRAFT_KEY}`, which is empty in `publicUrl`. `{CONTENT_SLUG}` is the value of the model's `slug` field: the
published one in `publicUrl`, the draft's in `previewUrl`. While it is blank
the link is not shown, and a template that uses it on a model without a slug
field is refused when the schema is deployed. Optional keys are omitted from
the output when they have no value. A model carries no webhooks of its own.

## Inquiry model

An `inquiry` model holds what visitors send through a site's form, its
**inquiries**, for the owner to handle in the admin UI. The site's server sends
each with an inquiry key ([openapi.yaml](openapi.yaml)), and its values are
checked as a content's are. The delivery API serves none of it, and no
`reference` field may point at it.

Inquiries hold what visitors send about themselves, so a schema with an
inquiry model is planned or deployed (`409 two_factor_required`), imported or
duplicated only while two-factor login is on, and two-factor login cannot be
turned off on the settings page while a space has one; deploy a schema without
it first. An owner who has lost the authenticator turns it off with a
[command](operations.md#losing-the-authenticator). Where else that data goes,
and what is left to the site, is in
[operations.md](operations.md#personal-data).

```json
{
  "name": "contact",
  "kind": "inquiry",
  "label": "email",
  "statuses": [
    {"name": "New"},
    {"name": "Replied"},
    {"name": "Closed", "archived": true}
  ],
  "fields": [
    {"name": "email", "type": "text", "required": true},
    {"name": "message", "type": "textarea", "required": true}
  ]
}
```

Its fields are what a form sends and, when `internal`, the owner's notes:
`text`, `textarea`, `number`, `boolean`,
`date`, `datetime` and `select`, none of them `unique`, since the same person may
write again, and none with a `default`, since an inquiry is kept as it was sent:
nothing is filled in or rounded. A field may not be named `status`, which is the
inquiry's own. It
takes `label`, but no `previewUrl`, `publicUrl` or `history`.

A field with `"internal": true` is the owner's, not the form's: it holds notes
such as who answers or what was done, is filled in on the admin UI, and sits
among the others where the model declares it. A form does not send it (sent, it
is `unknown_field`), it starts empty, so it cannot be `required`, and `submit`
does not carry it ([webhooks.md](webhooks.md)). Only an inquiry model's field
may be internal.

```json
{"name": "assignee", "type": "select", "options": ["Sato", "Suzuki"], "internal": true}
```

`statuses` lists the statuses its inquiries move through, at least one, in the
order the admin UI offers them. A new inquiry starts at the first.

| Key | Type | Rules |
|---|---|---|
| `name` | string | non-empty; unique within the model |
| `archived` | boolean | optional; an inquiry at an archived status is left out of the admin UI's list until the list is filtered by that status. The first status cannot be archived |
| `was` | string | optional; the name this status had, see [Renames](#renames) |

## Field

```json
{
  "name": "tags",
  "type": "reference",
  "model": "tag",
  "many": true
}
```

| Key | Type | Rules |
|---|---|---|
| `name` | string | `^[a-z][a-zA-Z0-9]*$`; not one of the system fields |
| `type` | string | one of the types below |
| *options* | | any other key must be an option allowed for `type`, or `was` or `help`, which every type takes, or `internal` on an inquiry model's field |

`id`, `createdAt`, `updatedAt`, `publishedAt` and `revisedAt` are **system
fields**: every content has them, the server manages them, and a field may not
take their names.

| Type | Allowed options |
|---|---|
| `text` | `required` `maxLength` `pattern` `unique` |
| `textarea` | `required` `maxLength` |
| `richtext` | `required` |
| `number` | `required` `min` `max` `integer` |
| `boolean` | `required` `default` |
| `date` | `required` |
| `datetime` | `required` |
| `select` | `required` `options` `many` |
| `media` | `required` `many` |
| `reference` | `required` `model` `many` |
| `slug` | `required` `pattern` |
| `custom` | `required` `customField` |
| `repeater` | `required` `customFields` |

A `slug` field is a second key of a list content, beside its id (see
[openapi.yaml](openapi.yaml)): a list model has at most one, and an object
model none. Its value is unique within the model without a `unique` option.

| Option | Type | Rules |
|---|---|---|
| `required` `unique` `integer` `many` `default` | boolean | |
| `maxLength` | integer | positive |
| `min` `max` | number | |
| `pattern` | string | a Perl-style regular expression, checked when the schema is deployed |
| `options` | array of string | non-empty, no duplicates, no commas in an option (checked when the schema is deployed); **required** on `select` |
| `model` | string | a model name; **required** on `reference`, and the model must exist in the same space |
| `customField` | string | a custom field name; **required** on `custom`, and must name a [custom field](#custom-field) of the same schema |
| `customFields` | array of string | custom field names; **required** on `repeater`, non-empty, no duplicates, and each must name a [custom field](#custom-field) of the same schema |
| `was` | string | a field name other than this one and not a system field, see [Renames](#renames) |
| `help` | string | non-empty; shown under the field's name in the editor, to say what the field expects |
| `internal` | boolean | an `inquiry` model's field only: filled in on the admin UI, not sent by a form (see [Inquiry model](#inquiry-model)) |

`default: true` on a `boolean` field sets it to `true` on a new content whose
`data` leaves it out; an explicit `false` is kept, and a `null` gets no default,
so the field reads as `false`. On output the
options of a field are written in alphabetical key order, so two equal fields
serialize identically.

## Custom field

A custom field is a group of fields defined once in the document's
`customFields` and used by any number of models through a field of type
`custom`:

```json
{
  "name": "seo",
  "fields": [
    {"name": "title", "type": "text", "maxLength": 60},
    {"name": "image", "type": "media", "help": "1200x630"}
  ]
}
```

| Key | Type | Rules |
|---|---|---|
| `name` | string | `^[a-z][a-zA-Z0-9]*$` |
| `fields` | array of [field](#field) | at least one; names unique within the custom field |

Its fields are written as a model's, with every type and its options except
`slug`, `custom` and `repeater`, and without `unique`, `internal` or `was`: renaming a custom
field, or a field inside one, is a removal and an addition. No field inside it may
be named `fieldId`, which names a repeater row's custom field.

A model uses it by name, and its field JSON holds only that name; the fields come
from the definition:

```json
{"name": "meta", "type": "custom", "customField": "seo"}
```

A field of type `repeater` holds any number of rows, each one of the custom fields
it lists, in any order:

```json
{"name": "blocks", "type": "repeater", "customFields": ["heading", "body"]}
```

A repeater sits only in a model, never in a custom field. A list of values of one
plain kind is a `many` field, not a repeater.

## Renames

A model or a field is matched by its name, so renaming one reads as a removal and
an addition: the model's contents, or the field's values, go with it.

`was` says it is the same thing under a new name:

```json
{
  "name": "article",
  "kind": "list",
  "was": "post",
  "fields": [{"name": "subtitle", "type": "text", "was": "lede"}]
}
```

The deploy renames it and keeps its contents, and the field's values, under the
new name. Nothing is lost, so a rename is **not**
destructive and needs no `force`; changing the type at the same time still is,
and tightening the options is checked against the stored content (see
[Changes](#changes)). Either is reported as its own change.

`was` is an instruction to the deploy, not part of the shape:

- The server stores the model and the field without it, so `GET
  /admin/api/v1/{space}/schema` never returns one and `pull` never brings one
  back. Leaving it in the source is harmless, and so is dropping it once
  **every space the schema is deployed to** has had the rename — a space still
  at the old shape reads the document without `was` as a removal and an
  addition.
- It must name something else: not the field or model itself, not a system field,
  and not another field or model the schema still declares. Two fields cannot be
  renamed from the same one.
- If the new name already exists in the deployed schema, the deploy falls back to
  a removal and an addition, which needs `force`.

A status of an [inquiry model](#inquiry-model) is renamed with `was` too, and its
inquiries move to the new name. Two statuses cannot be renamed from the same one,
nor from one the model still declares. Where a field or a model would fall back to
a removal and an addition, a status is taken away and another added: that is
refused while an inquiry is at the status, `force` or not (see
[Changes](#changes)), and needs no `force` otherwise.

## Content values

The schema also fixes what a content's `data` object may hold. Every key must be
a field of the model (`unknown_field` otherwise); a value that is `null`, a
whitespace-only string, or `[]` on a `many` field counts as **blank**, and
`required` rejects blank (`required`). Booleans are exempt: a missing or `null`
boolean is `false`. Otherwise:

| Type | Value | Checks (error `code`) |
|---|---|---|
| `text` | string | `maxLength` (`max_length`), `pattern` (`pattern`) |
| `textarea` | string | `maxLength` (`max_length`) |
| `richtext` | string, HTML (see below) | |
| `slug` | string `^[a-z0-9]+(-[a-z0-9]+)*$` (`slug`) | `pattern` (`pattern`) |
| `number` | number | `integer` (`integer`), `min` (`min`), `max` (`max`) |
| `boolean` | `true` / `false`; `{}` is taken as `false` | |
| `date` | `"YYYY-MM-DD"`, a real calendar date | |
| `datetime` | ISO 8601 with seconds optional and an explicit zone: `2026-09-20T10:00:00.000Z`, `2026-09-20T19:00+09:00`. Stored to the minute in UTC: seconds are dropped, so the second example is kept as `2026-09-20T10:00:00.000Z` | |
| `select` | one of `options` (`option`) | |
| `media` | an id: `^[A-Za-z0-9_-]{1,64}$` | |
| `reference` | an id: `^[A-Za-z0-9_-]{1,64}$` | the id of a published content of `model`, one with a draft included; a content never published, unpublished or that does not exist is refused when the content is created, saved or published (`reference`) |
| `custom` | an object of its fields' values, each checked as above; an error names the path, such as `meta.title`, and a key that is not one of its fields is `unknown_field` | |
| `repeater` | an array of rows, each an object naming its custom field in `fieldId` plus that custom field's fields' values, checked as in a `custom` value; an error names the path, such as `blocks[1].text` | a row that is not an object (`type`), a `fieldId` missing or not in `customFields` (`custom_field`) |

A `many` field takes an array of such values (`type` when not an array). A wrong
type is `type`. `unique` is checked by the server against both the draft and the
published data of the model's other contents (`unique`), and so is a `slug`,
always. A blank value is never taken, and nothing fills a blank `slug`.

A `richtext` value is HTML, and koya keeps and delivers it as it was sent,
neither cleaning nor checking it; only the `src` and `href` attributes that
start with `/media/` are made absolute on the way out. Whoever can write content, the owner in the admin UI or anyone
holding a management key, can put script in it, such as a `<script>` element,
an `onerror` attribute or a `javascript:` link. A site that renders it as HTML
sanitises it first, with a library such as DOMPurify, unless it trusts everyone
who can write.

A `custom` value is there when an object is given, `{}` included, and absent
when the key is missing or `null`; what the object holds does not decide it.
`false` is taken as `{}`, and an answer writes the value as `{}`.
`required` says two things, one on each side of the object:

| `required` on | means |
|---|---|
| the `custom` field | the object is always there; on its own it asks nothing of what is inside |
| a field inside the custom field | whenever the object is there, that field has a value |

So a custom field that must be filled in is a `required` custom field with
`required` fields inside, and one that may be left out but asks for its fields
once given is a custom field without `required`, with `required` fields inside.
A `boolean` field's `default` inside applies, as one at the top does, to a new
content created with the object; the editor starts the box checked whenever the
object is added.

A `repeater` value is an array of rows:

```json
[{"fieldId": "heading", "text": "Hi"}, {"fieldId": "body", "text": "<p>…</p>"}]
```

`[]` is no value, and `required` asks for at least one row. An error in a row
names it, as `blocks[0]` for the row itself and `blocks[1].text` for a field in
it. Booleans and datetimes in a row are normalised as at the top, and a
`boolean` field's `default` inside applies to the rows of a new content.

Validation failures come back as `422 validation_failed` with
`details: [{"field", "code", "message"}, …]`.

## Changes

`POST /admin/api/v1/{space}/schema/plan` and `PUT /admin/api/v1/{space}/schema`
describe the difference between the space's stored schema and the one sent as a
list of **changes**:

```json
{
  "op": "remove_field",
  "path": "blog.summary",
  "destructive": true,
  "description": "! - blog.summary (text)"
}
```

| `op` | Meaning | Destructive |
|---|---|---|
| `add_model` `add_field` | something new | no |
| `remove_model` `remove_field` | something gone | **yes** |
| `rename_model` `rename_field` `rename_status` | a `was` was matched, see [Renames](#renames) | no |
| `change_kind` | a model's `kind` changed; its contents and their history, or its inquiries, are deleted | **yes** |
| `change_statuses` | an inquiry model's statuses changed | no; refused while an inquiry is at a status taken away, see below |
| `change_field_type` | a field's `type` changed, the `model` a `reference` points at, or the `customField` a `custom` field uses | **yes** |
| `change_field_options` | a field's options changed | no, unless a custom field is dropped from a repeater's `customFields`; when tightened, refused while stored content does not fit, see below |
| `change_model_options` | `previewUrl` / `publicUrl` / `label` / `history` changed | no, unless `history` is taken away: the model's history is deleted |
| `change_webhooks` | the space's webhooks changed | no |
| `change_custom_fields` | the definitions in `customFields` changed | no |

Options are **tightened** when they can reject content the old ones accepted:
`required`, `unique` or `integer` turned on, `many` switched either way,
`maxLength` or `max` lowered, `min` raised, `pattern` changed, a value dropped
from `options`, or a custom field dropped from a repeater's `customFields`, where
a row of it is a misfit that names the row, such as `blocks[0]`. Adding one is an
ordinary options change.

A custom field's definition is kept as deployed, used by a model or not. For
every field that uses a changed custom field, the changes to the fields inside
are listed too, as `add_field`, `remove_field`, `change_field_type` or
`change_field_options` with the path `model.field.subfield`, and judged as at the
top. A repeater that lists the custom field gets them with the path
`model.field[customField].subfield`, such as `page.blocks[heading].level`: a
removed or retyped field goes from the rows of that custom field only, and a
tightened one is checked against those rows, a misfit's `field` naming the row,
such as `blocks[1].text`.

A tightened option, or a `required` field added to a model that has contents, is
checked against every stored published object and draft of the model (not the
history), unless the same deploy changes the model's `kind`, which deletes them. A value that does not fit it is listed under the change, as
`"misfits": [{"id", "label", "field", "version", "message"}]` with `version` `published`
or `draft`, and `label` the name the admin UI shows for the content (see the
model's `label`). The change's description ends with how many contents, or inquiries, do not fit. A deploy
with any is refused with `409 contents_do_not_fit`, `force` or not and before
`destructive_changes` is, and the
changes in `details`: change those contents under the schema as it is, then
deploy again. Stored content always fits the schema it is stored under. A
tightened option that every stored value fits is applied without `force`, except
a custom field dropped from a repeater's `customFields`, which is destructive as
well.

`path` is `webhooks` (the space's own), `customFields`, `model`, `model.field`,
`model.statuses` or, inside a custom field, `model.field.subfield` (`model.field[customField].subfield`
in a repeater), where a misfit's `field` is `field.subfield`, such as
`card.title`, or `field[index].subfield` in a repeater. A `PUT` whose changes
include a destructive one is refused with `409 destructive_changes` (the changes
in `details`) unless `?force=true` is given. A deploy carries a rename through
the contents, and takes the values of a removed field, or of one whose type or
target model changed (inside a custom field or a repeater's rows too), out of
every published object, draft and revision; it is applied whole or not at all.
A custom field dropped from a repeater's `customFields` takes its rows out of
every revision. Changing a model's `kind` makes it anew: its
contents and their history are deleted, as if the model were removed and added
again under the same name. A field added later under that name starts
empty. Taking `history` away from a model deletes the revisions of its contents;
giving it one starts its history with the next write.

An inquiry is kept as it was sent, so a tightened option of an inquiry model's
field, or a `required` field added to it, is not checked against stored
inquiries: it holds for what is sent next.
An `internal` field's is, as a content's, since the owner can change its value:
an inquiry whose value does not fit is listed under the change as a misfit with
no `version`. Turning a field `internal`, or back, is listed as the field
removed and added again: its values are taken out of every inquiry, and the
deploy needs `force`. A
status taken away is checked too: an inquiry at it is listed under `change_statuses` as a
misfit whose `field` is `status`, with no `version`, and the deploy is refused
with `409 contents_do_not_fit` as above. Move those inquiries to another status,
or rename the status with `was`, then deploy again. A field removed, renamed or
retyped is carried through the inquiries as through the contents.

A space whose server was upgraded to a koya that asks models for `history` had
`"history": true` given to every model it held then, since their history had
been kept until that upgrade.

## Example

```json
{
  "koyaSchema": 1,
  "webhooks": [
    {"label": "revalidate", "url": "https://example.com/api/revalidate"},
    {"label": "preview-build", "url": "https://preview.example/hook", "only": ["blog"]}
  ],
  "models": [
    {
      "name": "blog",
      "kind": "list",
      "publicUrl": "https://example.com/blog/{CONTENT_SLUG}",
      "label": "title",
      "history": true,
      "previewUrl": "https://example.com/blog/{CONTENT_SLUG}?draft-key={DRAFT_KEY}",
      "fields": [
        {"name": "title",   "type": "text", "required": true},
        {"name": "slug",    "type": "slug", "required": true},
        {"name": "cover",   "type": "media"},
        {"name": "content", "type": "richtext"},
        {"name": "tags",    "type": "reference", "many": true, "model": "tag"},
        {"name": "meta",    "type": "custom", "customField": "seo"}
      ]
    },
    {
      "name": "tag",
      "kind": "list",
      "fields": [{"name": "name", "type": "text", "required": true}]
    },
    {
      "name": "about",
      "kind": "object",
      "fields": [{"name": "body", "type": "richtext"}]
    }
  ],
  "customFields": [
    {
      "name": "seo",
      "fields": [
        {"name": "title", "type": "text", "maxLength": 60},
        {"name": "image", "type": "media"}
      ]
    }
  ]
}
```
