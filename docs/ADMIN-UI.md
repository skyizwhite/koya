# The admin UI

koya's admin UI is the web app the server serves at its own root: one owner, any
number of spaces. It is where spaces are made, where content is written,
published and previewed, where images live, and where keys are made.

What it does **not** do is edit the schema. Models and fields are defined in a
site's own repository — `koya.config.ts` with
[koya-ts-sdk](https://github.com/skyizwhite/koya-ts-sdk) — and reach the server
with `koya deploy`. The admin UI reads that schema and builds its lists and
forms from it. **Spaces are the other way round**: a space owns the contents,
media and keys inside it, so it is made and deleted here, and a deploy only ever
changes the models of a space that already exists.

Every page ends with a footer showing the running koya version and a link to its
source code.

- [Logging in](#logging-in)
- [Spaces](#spaces)
- [A space](#a-space)
- [Contents of a model](#contents-of-a-model)
- [The editor](#the-editor)
- [Drafts, publishing and previews](#drafts-publishing-and-previews)
- [History](#history)
- [The webhook delivery log](#the-webhook-delivery-log)
- [Schema deploys](#schema-deploys)
- [Media](#media)
- [Keys](#keys)
- [Settings: time zone, two-factor login and sessions](#settings-time-zone-two-factor-login-and-sessions)
- [What the UI leaves out](#what-the-ui-leaves-out)

## Logging in

![The login page](img/login.png)

The login page asks for the **owner secret** — the `KOYA_SECRET` the server was
started with — and, when two-factor login is on, for the current **one-time
code** from an authenticator app. There are no user accounts: whoever knows the
secret is the owner.

- Above the secret stands a fixed **Account**, `owner`, which cannot be changed
  and is not read. It is there for password managers, which keep a password
  under an account name: the secret is saved as the password of `owner` on the
  server's address, and the one-time code can be saved with it.
- A failed attempt never says which of the two was wrong. A wrong secret locks
  nobody out: the secret is at least 32 characters, too long to guess.
- A one-time code is short enough to guess, so after five wrong codes within
  the same 30 seconds every attempt is refused until the next code comes up.
  Only an attempt with the right secret counts, and a code once used does not
  log in again, even after a restart.
- With a `KOYA_SECRET` shorter than that, the page says so and asks for nothing;
  the rest of the server runs as usual until a longer one is set and the server
  restarted. Sessions made under the secret before end as well.
- A session stays open while the admin UI is in use, ends a day after the last
  request, and survives a server restart or a redeploy. Starting the server with
  another `KOYA_SECRET` ends every session.
- A page opened without a session goes to the login page and comes back to that
  page after logging in. A button pressed on a page left open after the session
  ended leaves the page as it is, with what was typed in it, and says so at the
  top with a link that logs in in a new tab; after that, press it again.
- An editor with changes that are not saved asks before the page is left.
- **Log out** is in the header of every page.
- The result of what is done on a page shows briefly at the top of the screen.
- The UI works on a phone as well.

## Spaces

The first page lists the spaces, each with its number of models and media files
under its name, and is where they are made, duplicated and deleted.

![The spaces, and where a new one is made](img/spaces.png)

- **New space**, at the top right, asks for a name: lowercase letters, digits and
  hyphens. The name is the space's id — it is in every admin URL and in the
  delivery API — so it cannot be changed afterwards. A name already taken is
  refused.
- A new space is empty: deploy a schema to it with `koya deploy` to give it
  models.
- Each space's card has a menu, behind its … button, with **Duplicate** and
  **Delete**; each opens a dialog.
- **Duplicate** asks for the new space's name, offering
  `<space>-copy`, and makes a space of that name with the source's models and
  webhooks, every content under the same id with its draft, dates and history,
  and a copy of each media file under the same id. Every rich text image of
  the copy, in its history too, points at the copy's file. The keys are not copied, and the copy has its own webhook secret
  and new preview keys, so nothing that opens the source opens the copy: it is
  made for a second environment, such as a site's development, with keys of
  its own. The name is checked as **New space** checks it, and a name already
  taken is refused in the dialog. A media file missing from the library stops
  it, and nothing is made; so does a media added to or deleted from the source
  while its files are copied, and duplicating again takes it. The copy's deploy log starts with one deploy, named
  for whoever duplicated it, and its webhook log is empty. Nothing is sent to
  the webhooks. **Enable sync** in the dialog makes the source the copy's
  origin, which the copy can take contents from again (see
  [A space](#a-space)). A copy whose origin is deleted has none.
- **Delete** asks for `delete <space>` to be typed, and its **Delete space**
  button is on only while the text matches exactly. It removes the space with
  everything in it — models, contents, media, keys and the webhook log. It
  cannot be undone.
- **Import**, beside **New space**, takes a zip made by a space's **Export** and
  makes that space again under its own name with everything as it was: its
  models and webhooks, every content with its draft and, for a model that keeps
  one, its history (an archive exported before models asked for a history is
  read as every model keeping one), its media, its
  keys and its webhook secret. A site's `.env` keeps working against the new
  instance. The name must be free, or the space must be empty; otherwise the
  import is refused and nothing changes. So is an archive whose `space.json` is
  over 100 MB or a media file over the upload limit, and one whose entries are
  not the size their headers say. Every content is checked as creating it would
  be — it must fit its model, its ids and unique values must not repeat, and its
  timestamps need a date, a time and a zone (they are kept in UTC) — and a key
  that another space already holds is refused; the first problem is named
  and nothing changes. Each version in a content's history keeps what fits its
  model's fields' types: a key that is not a field, a value not of its field's
  type, several values under a field that cannot hold several and a row of a
  custom field its repeater does not list are left out. The
  options a field has now, such as `required` or `maxLength`, are not asked of
  it. Slugs are taken as they are: contents that share one are
  imported, and find nothing by that slug until one is changed. Nothing is sent
  to the webhooks. A bar
  shows the upload; the server then makes the space in one step and answers
  nothing else until it is done.

## A space

A space's page lists its models in the schema's order — a list icon for a `list`
model, braces for an `object` model — with the number of contents in each list
model, and links to **Schema Deploys**, **Media** and **Keys**. A list model
opens its contents; an object model opens straight into its editor.

![A space: its models and its webhooks](img/models.png)

**Export** downloads the whole space as a zip for **Import** on the spaces page.
Keep the file as privately as the database: it holds every draft and the space's
secrets.

A space duplicated with **Enable sync** shows *fork of* its origin beside its
name, linking to the origin's page, and has a **Sync** button between **Keys**
and **Export**. Sync asks first, then replaces every content of the
space, with its drafts, dates and history, and its media by those of its
origin, as a duplicate copies them: a content and a media keep their ids, so a
media's URL is the origin's but for the space's name and stays the same from
one sync to the next, and each draft has a new preview key. Only a media file
the space does not have yet is copied. A content or media the origin does not
hold is gone, with its file. History is taken
only for a model of the space that keeps one. The space's models, webhooks,
webhook secret, keys and logs stay as they are, nothing is sent to the
webhooks, and the origin is not changed. It is all done in one step: if
anything stops it, such as a media file missing from the origin's library or a
media added to the origin while its files are copied, the space is left as it
was.

The button is on only while the two spaces' models hold the same contents:
the same models of the same kinds, with the same fields of the same types and
options, custom fields included where a model uses them. What a site's
environment sets is not compared: webhooks, a model's preview and public URLs,
its label and whether it keeps a history, a field's help text, a boolean's
default, which only a new content takes, the order of a select's options and
of the kinds of row a repeater takes, and the order of models and fields. While they
differ, the button's tooltip lists each difference as a deploy names it, from
the space towards its origin.

Underneath, **Webhooks** shows every webhook of the space with its label, its URL
and the models it covers — *all models*, or a few named ones. Webhooks are part
of the schema, so they are read-only here; change the schema's `webhooks` and
deploy. Each row opens the [delivery log](#the-webhook-delivery-log) filtered to
that webhook; *View log →* beside the heading opens it unfiltered.

## Contents of a model

A list model's page is a table: a status badge, then one column per field of the
model. Clicking anywhere in a row opens the editor. **Webhooks** in the header
opens the delivery log filtered to this model.

![Contents of a list model](img/list-contents.png)

- Every field gets a short preview: rich text as plain text, a reference as the
  referenced content's label, a media as a small thumbnail (the first of a `many`
  one, with how many more), a `many` field as its
  values comma-separated, a custom field as the `name: value` of each field
  inside on one line (a reference inside as its content's label, a media as its
  file name, and one that is gone as its id), a repeater as its number of rows
  (*2 rows*), an empty field as `—`.
- A row shows its **draft** when it has one, so the table reflects what is being
  worked on rather than what is live.
- Contents are listed newest first, 20 to a page, with **Previous** / **Next**
  underneath when there are more.
- **New content** opens an empty editor.

### Object models

An `object` model holds exactly one content — an about page, the site's
settings — so it has no list. The content is part of the model: the model's
link opens its editor, empty until the first save, and the editor stays at the
model's URL. It carries the **Webhooks** button the list would have, and has no
**Delete**: the content goes only with its model.

### Finding one

A search box and a status filter sit above the table, and the column headers
sort. The search goes as the typing stops and the status as it is picked; there
is no button.

- The search matches the model's text fields — `text`, `textarea`, `slug` and
  `richtext`, whose text is searched without its tags, those inside a custom
  field or a repeater's rows included — and a whole content id. It looks at what the table shows: the
  draft, when there is one.
- The status filter offers the three badges: `draft`, `published` and
  `published+draft`.
- The header of a `text`, `slug`, `number`, `boolean`, `date` or `datetime`
  field sorts and carries a faint ↕; any other field's does not. Clicking one sorts by it (↑),
  clicking it again turns it around (↓), and a third click goes back to the
  default order, newest created first. The system fields (created, updated,
  published, revised, id) can be sorted by as well.

The count beside the heading reads *3 of 120* while anything is filtered.
**Clear**, beside the status filter, drops both and keeps the sort.
All three are in the URL, so the list as you are reading it is a link.

### Doing it to several at once

A checkbox per row, and one in the header for the whole page. Tick any and a
bar appears below the table with **Publish**, **Unpublish** and **Delete**; each
asks first. No row moves for it, and while the table runs past the bottom of the
screen the bar stays there, in reach.
Filter first and select the page: *status = draft*, select all, Publish.

Each content goes through the same path a single one takes, so validation and
webhooks are the same, and a content another refers to is refused here too. One
that fails leaves the rest done, and the message says how many could not and
why — *Published 2 contents. 1 could not be: title is required*. One with
nothing to do is left alone and counted — *Published 2 contents. 5 were already
published.*

## The editor

The editor is a form generated from the model. Each field is labelled with its
name, its type and, when required, a red `*`; a field with a `help` text shows
it under that line. The breadcrumb names the content
by its model's `label` field, or by its id.

![Editing a content](img/editor.png)

| Field type | Control |
|---|---|
| `text`, `slug` | text input; a `slug` is typed, and nothing fills a blank one |
| `textarea` | multi-line text |
| `richtext` | a rich text editor; its image button opens the media picker |
| `number` | number input |
| `boolean` | checkbox — unchecked means `false`; a field with `default: true` starts checked on a new content |
| `date` | date picker |
| `datetime` | date and time picker to the minute, in the time zone chosen under **Settings** |
| `select` | radio buttons, or checkboxes when `many`; one that is not required has a **None** button for no value |
| `reference` | a card for each content it holds — its label and status, opening that content's editor when clicked, and × to take it out — with **Select** (one) or **Add** (`many`), which opens the reference picker. A `many` one's cards are moved by dragging the handle (⠿) or by **↑** / **↓** |
| `media` | thumbnail with **Select** (opens the media picker) and, once it holds an image, **Clear**; a `many` one is a row of thumbnails, each moved by dragging it or by ← and →, and removed by ×, with **Add**, which opens the picker to select several at once |
| `custom` | a box of the controls of the custom field's fields, under a heading like any field's: its name, `custom`, a red `*` when required, and its help beside them. One that is not required starts absent with an **Add** button and, once there, has a **Remove** button; a required one is always there and has neither. Only one that is there is saved, its required fields asked for, and a box left unchecked inside it is `false` |
| `repeater` | its rows under a heading like any field's: its name, `repeater`, a red `*` when required, and its help beside them. Each row is a box headed by its custom field's name, with a drag handle (⠿), **↑** / **↓** to move it and **×** to remove it, holding the controls of that custom field's fields. Under the rows, a dropdown of the repeater's custom fields and **Add row** add a row of the one chosen at the end; rich text in it starts its own editor. Rows are reordered with the buttons or by dragging the handle |

- The reference picker lists the target model's contents, drafts included, by
  label and status, newest first, twenty at a time and more as the list is
  scrolled, with a box that searches them as the content list's does. For one
  reference a click selects the content and closes it; for `many` the clicks
  mark contents and **Add** puts them after the cards there, and a content the
  field holds already is not offered.
- A reference to a content that no longer exists is kept and shown as
  *(missing)*, without a link, so a save never drops it silently.
- When validation fails the page comes back with a summary at the top and the
  message under each offending field, inside a custom field or a repeater's
  row too; nothing is saved.

The sticky bar at the top of the editor carries the model's name, the
content's id and its status badge, the created/updated times, then — where the
content can be seen on the left, what can be done to it on the right. On a phone
the times and those buttons are folded away until the toggle at the bar's
right shows them:

| Button | What it does |
|---|---|
| **Preview draft** | opens the model's preview URL for this draft — shown when the schema gives the model a `previewUrl` and a draft exists, and, when the URL uses `{CONTENT_SLUG}`, the draft's slug is not blank |
| **Published page** | opens the content on the site — shown when the schema gives the model a `publicUrl` and the content is published, and, when the URL uses `{CONTENT_SLUG}`, the published slug is not blank |
| **History** | the content's revisions, and where an old version is restored from — shown when the model keeps a history, see [History](#history) |
| **Webhooks** | an object model's delivery log — shown while a webhook covers the model |
| **Discard draft** | throws the draft away and goes back to the published version — asks first |
| **Duplicate** | opens a new content's editor holding this content's draft, or its published version when it has no draft, with its `slug` and `unique` fields left empty — not on an object model's content |
| **Save draft** | saves the form as a draft, leaving what is published untouched — on only while the form holds a change |
| **Publish** | validates and publishes the form as it stands — asks first |

**Save draft** and **Publish** store the whole form, and **Discard draft** throws
away the draft the editor shows, so they are refused when the content was
changed elsewhere — through the admin API, or in another tab — after
the editor was opened. The page stays as it is, with what was typed, and says so
with a link that opens the content again to see the change.

**Duplicate** stores nothing by itself: the new editor says whose copy it holds,
under a banner with **Cancel**, which goes back to the original, and the copy
becomes a content only when it is saved or published, as any new one does —
with its own history when the model keeps one, and the webhooks told of a
`draft` or a `publish`. Until
then **Save draft** is on and leaving the page asks first. A copy asked for of
a content the model does not have opens an empty editor that says so.

At the bottom, the **Danger zone** holds **Unpublish** (takes the content off the
delivery API, keeping its data as a draft) and **Delete** (removes it for good;
an object model's content has none). Both ask first. A
content that another content refers to through a `reference` field, one inside a
custom field or a repeater's rows included — in its
published data or its draft — can be neither: the page comes back saying how
many refer to it. Below the danger zone, set apart by a line, **Referenced by** lists them,
closed until it is opened, each by its label and model, linked to its editor. Take it out of those contents first.

## Drafts, publishing and previews

A content is in one of three states, shown as its badge:

| Status | Meaning |
|---|---|
| `draft` | never published, or unpublished; invisible to the delivery API |
| `published` | live, with no unpublished edits |
| `published+draft` | live, with newer draft edits alongside it |

- Saving a draft makes a **new preview link**; previously shared preview links
  stop working.
- Publishing clears the draft and updates the revised time. The original
  published time stays through later publishes.
- Unpublishing keeps the data as a draft.
- The editor offers only what the status allows: **Unpublish** while published,
  **Discard draft** while published with a draft. The full table is in
  [API.md](API.md#managing-content).
- Every write notifies the webhooks that cover the model, as its kind: a draft
  save, a publish, an unpublish, a discard, whether the model keeps a history or
  not. So does
  deleting a content: as a delete when it was published, as a discard when it
  was only a draft.

## History

A model keeps a history when the schema says so (`"history": true`, `:history t`
in `defmodel` — see [SCHEMA.md](SCHEMA.md#model)). For its contents every write
is kept — each draft save, publish, unpublish and discard — with who made it
(the owner, or a management key by its label) and when. A save that changes
nothing makes no entry, so every entry has a change to show. Nothing is pruned
by itself; **Clear history** deletes a content's history (see below), deleting
the content deletes its history with it, and a deploy that
takes `history` away from the model deletes the history of all its contents.

A model without `history` keeps none: its editor has no **History** button, and
the history page of one of its contents answers *Not found*.

**History** in the editor shows it newest first, 20 to a page, in two views:

| View | Shows | Each one compared with |
|---|---|---|
| **All changes** | every revision | the revision before it |
| **Published** | the versions that were live | the version published before it |

![A content's history: each revision, the fields it changed](img/history.png)

Each revision is badged by what it was — *Draft saved*, *Published*,
*Unpublished* or *Draft discarded* — with when and by whom, and drawn as the
fields it changed, the old value on the left and the new one on the right. The
oldest one in the view shows every field it had. A custom field shows each field
inside as a `name: value` line, and a repeater each row as a
`customField: field: value; field: value` line. Rich text is shown formatted,
and as plain text inside a custom field or a repeater row;
references and media carry their label or file name while they still exist.

**Clear history**, beside the tabs while there is any, deletes every version of
the content after asking first. The content, published and drafted, stays as
it is, and its next write starts its history again. It cannot be undone, and
sends no webhook.

**Restore** opens the editor with that version in the form, under a banner
saying which version it is. Nothing is stored until **Save draft** or
**Publish** — restoring never touches what is live by itself, and **Cancel**
goes back to the current data.

The schema and the space may have changed since the version was written, so not
everything always comes back. The banner lists each field that did not: a value
that no longer fits the field, or a unique value or slug another content has
taken since, leaves the current value in place, and a reference to a content
now missing or unpublished, or a media that has since been deleted, is dropped.
A custom field comes back as one value: a reference inside it to a content now
missing or unpublished, or a media that is gone, is dropped, and the banner
names the custom field. A
repeater comes back with its rows the same way, and the banner names the
repeater. A field removed from the model,
or given another type, took its old values out of the history with it, and a
custom field dropped from a repeater took its rows out of the history. A deleted
content cannot be restored at all: its history went with it.

## The webhook delivery log

The delivery log is the last 20 calls the space's webhooks made, newest first,
on one page; **View log →** on the space page opens it. A row names the webhook
and the model, and carries the outcome as a badge:

| Badge | Meaning |
|---|---|
| a 2xx status, green | the receiver accepted the call |
| any other status, red | it answered, and refused |
| *no response*, amber | the call never arrived: DNS, a refused connection, a timeout |

Opening a row shows the event, the URL it posted to, a link to the content that
changed, how long the call took, the error when there was one, and the start of
**the response body** as the receiver sent it — which is where a revalidation
hook's own error message usually is. A receiver on a loopback or private address
has no body here, only its status (see [SCHEMA.md](SCHEMA.md#webhook)).

![The delivery log, one row open](img/webhooks.png)

Two selects above the list narrow it to one webhook, to one model, or to both.
The same views are reached by link: a webhook row on the space page opens that
webhook's calls, and **Webhooks** on a model's page opens the calls a change to
that model set off. **Clear**, beside the selects, drops both.

Nothing here is retried, and nothing is kept beyond the newest 20 calls of a
space: this is a log to glance at after a publish, not an audit trail.

## Schema deploys

**Schema Deploys** on the space page shows what each deploy of the space's
schema changed, newest first.

![What each deploy changed](img/deploys.png)

Each entry says how many changes it carried, whether any was destructive, who
deployed it — the owner, or a management key by its label — and when. Under that
is the diff, one line per change, as `koya plan` prints it:

| Line | Meaning |
|---|---|
| `+ blog.title (text)` | something new, in green |
| `~ blog.title renamed from heading` | a rename |
| `~ blog options changed (publicUrl none -> "https://…")` | a change, with what moved |
| `! - blog.summary (text)` | something gone, with what was stored in it, in red |
| `~ blog.title options tightened (maxLength 100 -> 50)` | options that accept less; every stored value fitted them |

A `!` marks a change that can hide or invalidate stored content — the ones a
deploy refuses without `force`.

Only the changes are kept, not the schema as it was; read that from the space
page or with `koya pull`. A deploy that changed nothing leaves no entry, and the
newest 100 of a space are kept.

## Media

**Media** on the space page opens the space's image library.

![The media library](img/media.png)

- **Upload** takes PNG, JPEG, GIF and WebP, as many at once as are chosen, up
  to 20 MB each. They are sent one after another, and a dialog shows how far
  that is, as an import's does. Once all are added it closes and the toast says
  so; otherwise it stays open and lists each file not added and why. A file that
  is refused does not stop the rest; anything else, such as a lost connection,
  stops the sending, and the dialog says the rest were not sent. Closing the
  dialog does not stop the sending, and what was not added is then told in the
  toast. The grid is
  then drawn again at its first page, for what the search box says. A photo's
  metadata, its GPS position included, is not kept; its orientation is.
- The grid is thumbnails, newest first, with paging underneath. The search box
  matches file names as the typing stops.
- Clicking a thumbnail opens a preview with the file's name, dimensions, size
  and upload time, an **alt text** box to save, and **Delete**.
- A file that any content still uses — as a `media` value or inside rich text,
  inside a custom field or a repeater's rows too —
  cannot be deleted: the button says how many contents use it, and the preview
  lists them under the alt text box, as **Used by**, closed until it is opened,
  each by its label and model, linked to its editor. Take it out of those contents first.
- Each card has a checkbox, and **Select all** sits above the grid. With a
  selection, **Delete** appears and asks first. A file still in use is skipped,
  the rest go, and the message says how many could not and why.

The same library opens as a picker inside the editor — from a `media` field's
**Select** button and from the rich text editor's image button, where a click
picks the file, and from a `many` media field's **Add**, where clicks mark
several files and **Add** adds them in the order they were marked. The
picker searches, scrolls through the library and uploads too, the same way, so
an image can go straight from the desktop into a content.

## Keys

koya has four kinds of key, each for one job:

| Key | Made where | Used for |
|---|---|---|
| owner secret | `KOYA_SECRET`, where the server runs | logging into this UI |
| management key | a space's **Keys** page | `koya deploy` and the admin API for that space |
| delivery key | the same page | reading that space's published content through the delivery API |
| webhook secret | one per space, on the same page | signing the webhooks koya sends |

Everything but the owner secret belongs to one space, so the space's **Keys**
page holds all of it.

![Delivery keys, management keys and the webhook secret](img/keys.png)

- **Delivery keys** are what a site uses to read this space's published content.
  Safe to put where a front end can reach it.
- **Management keys** are what `koya deploy` and the admin API use. A key reaches
  this space and nothing else, and it cannot log into this UI, just as the owner
  secret cannot call the admin API.
- **Create key** takes an optional label and shows the key once. A lost key
  cannot be recovered: delete it and make another. Deleting a key stops whatever
  used it.
- The **Webhook secret** is sent with every webhook of the space so the receiver
  can check the call came from koya, and can be rotated here.

How a site sends each key is in [API.md](API.md).

## Settings: time zone, two-factor login and sessions

**Settings** in the header holds what applies to the whole server rather than
to one space. Keys are not here: they belong to a space, and are made on its
**Keys** page.

![The instance settings](img/settings.png)

**Time zone** is the zone every page shows times in — created and updated at,
the list previews, and `datetime` fields, which are also entered in it. Type an
IANA name (`Asia/Tokyo`, `Europe/Berlin`; the box offers the zones the server
knows) and save; the line underneath shows the current time in it as a check.
The default is UTC. What the delivery API returns is not affected: it stays UTC.

**Two-factor login** adds a one-time code to the login page. **Set up two-factor
login** shows a QR code to scan with an authenticator app; entering a current
code turns it on. Turning it off asks for a current code as well. Either way,
every other session ends; this one goes on.

With the authenticator lost, stop the server and delete the secret from the
database on the volume — `sqlite3 /data/koya.db "DELETE FROM settings WHERE key
= 'totp_secret'"` — and the owner secret alone logs in again.

**Log out other sessions** ends every session but this one, such as a browser
left logged in somewhere else.

## What the UI leaves out

- Editing the schema: the models and custom fields of a space belong to the
  site's repository (see [SCHEMA.md](SCHEMA.md)); custom fields have no page of
  their own, and show only inside the editor. Making and deleting the space itself does belong here.
- User accounts and roles: there is one owner.
- History over the APIs: revisions are read and restored in the admin UI only.

For the reasoning behind these, see [the decision records](../adr).
