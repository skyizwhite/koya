<p align="center">
  <img src="assets/icon.svg" alt="" width="160" height="160">
</p>

# koya

[![CI](https://github.com/skyizwhite/koya/actions/workflows/ci.yml/badge.svg)](https://github.com/skyizwhite/koya/actions/workflows/ci.yml)

A small, self-hosted headless CMS optimized for personal use.

- **One user, many spaces.** Only you sign in, and each of your sites gets a
  space of its own, with its content, media and keys kept apart from the others.
- **Models are code.** Your schema lives in your site's repository, typed, and
  is deployed from an npm script — with a plan first, and a question before
  anything destructive.
- **A simple admin UI that does the job.** Content with drafts and previews,
  version history for the models that keep one, a media library, what the
  latest webhook calls answered, and a log of recent schema deploys.
- **Your site, built the way you want.**
  [koya-ts-sdk](https://github.com/skyizwhite/koya-ts-sdk) reads content with
  types generated from your schema, references embedded on request, and
  webhooks tell your site when content is edited or published, or a deploy
  changes what is served, so it can revalidate or rebuild just what changed.
- **Light and fast.** One executable natively compiled by SBCL, with an
  embedded SQLite database and pages rendered on the server.
- **Easy to set up and to keep running.** One Docker image and one volume to
  back up, no database server, and migrations that apply themselves when you
  upgrade.

## Quick start

### 1. Run the server

Make the server's secret first. It is the password you log in to the admin UI
with, so keep it, in a password manager for instance:

```sh
openssl rand -hex 32
```

Then start the server with it:

```sh
docker run -d --name koya \
  -p 3100:3100 \
  -v koya-data:/data \
  -e KOYA_SECRET=<your secret> \
  -e KOYA_BASE_URL=http://localhost:3100 \
  ghcr.io/skyizwhite/koya:latest
```

or, next to your site in a compose file, with `KOYA_SECRET=<your secret>` in the
`.env` beside it:

```yaml
services:
  koya:
    image: ghcr.io/skyizwhite/koya:latest
    ports: ["3100:3100"]
    volumes: ["koya-data:/data"]
    environment:
      KOYA_SECRET: ${KOYA_SECRET:?}
      KOYA_BASE_URL: http://localhost:3100
volumes:
  koya-data:
```

### 2. Make a space and its keys

Open <http://localhost:3100>, log in with `KOYA_SECRET`, and make a **space** —
one per site, e.g. `website`. On its **Keys** page, make

- a **delivery key** (`koya_…`), which reads published content, and
- a **management key** (`koya_mgmt_…`), which deploys the schema and manages
  content. Keep it on the server side.

```sh
# your site's .env
KOYA_URL=http://localhost:3100
KOYA_SPACE=website
KOYA_DELIVERY_KEY=koya_…
KOYA_MANAGEMENT_KEY=koya_mgmt_…
```

### 3. Define your models

```sh
npm install github:skyizwhite/koya-ts-sdk#v0.8.0
```

```ts
// koya.config.ts
import { defineConfig, defineSchema } from "koya-ts-sdk";

export default defineConfig({
  schema: defineSchema({
    webhooks: [{ label: "revalidate", url: "https://example.com/api/revalidate" }],
    models: [
      {
        name: "blog",
        kind: "list",
        label: "title",
        history: true,
        publicUrl: "https://example.com/blog/{CONTENT_SLUG}",
        previewUrl: "https://example.com/blog/{CONTENT_SLUG}?draftKey={DRAFT_KEY}",
        fields: [
          { name: "title", type: "text", required: true },
          { name: "slug", type: "slug", required: true },
          { name: "cover", type: "media" },
          { name: "body", type: "richtext", required: true },
          { name: "tags", type: "reference", model: "tag", many: true },
        ],
      },
      {
        name: "tag",
        kind: "list",
        label: "name",
        fields: [
          { name: "name", type: "text", required: true },
          { name: "slug", type: "slug", required: true },
        ],
      },
    ],
  }),
  types: { out: "src/koya.gen.ts" },
});
```

```json
{
  "scripts": {
    "koya:plan": "koya plan",
    "koya:deploy": "koya deploy",
    "koya:types": "koya types"
  }
}
```

```sh
npm run koya:plan     # what the deploy would change
npm run koya:deploy   # apply it; the editor now has these models
npm run koya:types    # src/koya.gen.ts: a type per model
```

### 4. Fetch content

```ts
import { createClient } from "koya-ts-sdk";
import type { KoyaModels } from "./koya.gen.ts";

const koya = createClient<KoyaModels>({
  baseUrl: process.env.KOYA_URL!,
  space: process.env.KOYA_SPACE!,
  deliveryKey: process.env.KOYA_DELIVERY_KEY!,
});

const { contents, totalCount } = await koya.getList("blog", {
  limit: 10,
  orders: ["-publishedAt"],
  filters: "title[contains]hello",
  include: ["tags"], // tags come back as tag contents, not ids
});

const post = await koya.getListContentBySlug("blog", slug);                  // one content, by its slug
const preview = await koya.getListContentBySlug("blog", slug, { draftKey }); // its draft, for a preview page
```

Each content is typed by its model — `post.cover?.url`, and
`post.tags?.[0]?.name` with `include` — and carries the system fields `id`,
`createdAt`, `updatedAt`, `publishedAt` and `revisedAt`.

A delivery key in the browser is visible to anyone who loads the page. Keep
draft keys on preview pages.

Writing content from code, uploading media and more are in the
[koya-ts-sdk README](https://github.com/skyizwhite/koya-ts-sdk#readme).

### 5. Revalidate on publish

koya calls the webhooks your schema declares when content is edited or
published, or a deploy changes what is served, so your site can revalidate or
rebuild. What each call carries and how to check it are
in [docs/webhooks.md](docs/webhooks.md).

## Documentation

| | |
|---|---|
| [koya-ts-sdk](https://github.com/skyizwhite/koya-ts-sdk) | the TypeScript client and the `koya` CLI |
| [docs/lisp-sdk.md](docs/lisp-sdk.md) | the Common Lisp SDK |
| [docs/schema.md](docs/schema.md) | models and fields, the rules content values meet, what a deploy changes |
| [docs/openapi.yaml](docs/openapi.yaml) | the delivery and admin APIs: queries, what comes back, errors, as an OpenAPI 3.1 document |
| [docs/webhooks.md](docs/webhooks.md) | what a webhook is sent: events, payloads, delivery |

## Running it

The image is `ghcr.io/skyizwhite/koya` for `linux/amd64` and `linux/arm64`:
`latest` and `X.Y.Z` / `X.Y` are releases, `edge` follows `master`.

| Variable | Required | Meaning |
|---|---|---|
| `KOYA_SECRET` | yes | the admin UI's login password, at least 32 characters. With a shorter one, or none, the server runs but logging in is off |
| `KOYA_BASE_URL` | yes | the server's public http or https URL, e.g. `https://cms.example.com`: media URLs, the same-origin check, the Secure cookie flag and HSTS (sent only for an https URL) use it |
| `KOYA_PORT` | no | listen port, default `3100` |
| `KOYA_WORKERS` | no | how many requests are answered at once, a whole number of 1 or more, default `4`. More than the host's CPU cores gains nothing |
| `KOYA_DB_PATH`, `KOYA_MEDIA_DIR` | no | default `/data/koya.db` and `/data/media` |
| `KOYA_ENV` | no | `production` (default) hides error details; `dev` shows them |

Without `KOYA_BASE_URL`, or with a `KOYA_BASE_URL`, `KOYA_PORT` or
`KOYA_WORKERS` that is not what its row says, the server does not start.

The server logs to standard output, a line per event, such as
`2026-11-21 09:00:00 [WARN ] <KOYA.AUTH>: a login was refused: wrong secret`.
It never writes a secret, a key, a session cookie, a one-time code, a webhook's
URL, or the query string of a request's URL or Referer, where a preview's
`draftKey` travels.

The image declares `GET /health` as its `HEALTHCHECK`, and the server stops
cleanly on `docker stop`.

**Mount a persistent volume on `/data`**: it holds the database and the uploaded
media. Copying it while the server runs can lose the latest writes, so back it
up with `koya backup`, which copies the database whole as it is at one moment,
and the media with it, without stopping the server. Give the container a
directory of yours for backups, such as `-v /srv/koya-backups:/backups`, then:

```sh
docker exec koya koya backup /backups/2026-12-04
```

The backup is a new directory holding `koya.db` and `media/`; keep it wherever
your backups go. Take one before upgrading too, as migrations only go forward.
To put one back, stop the server, restore into its volume with the image it
runs, and start it again; `koya restore` refuses while a server has the
database open, and one cut short is finished by running it again:

```sh
docker stop koya
docker run --rm -v koya-data:/data -v /srv/koya-backups:/backups \
  ghcr.io/skyizwhite/koya:latest restore /backups/2026-12-04
docker start koya
```

`/data/archives` holds only an export on its way out or an import on its way in,
and a backup leaves it out. To move one space to another server, use **Export**
on its page and **Import** on the new server's spaces page, whatever its size;
its keys come along, so the site's `.env` keeps working.

## License

- **The server** is under the [GNU Affero General Public License v3.0 or
  later](LICENSE): running a modified server for others means offering them its
  source, which the admin UI's footer links to.
- **The SDKs** are under the MIT License, so a site that uses them is not bound
  by the AGPL: [koya-ts-sdk](https://github.com/skyizwhite/koya-ts-sdk), and the
  SDK files of this repository listed in
  [docs/lisp-sdk.md](docs/lisp-sdk.md#license) ([LICENSE-MIT](LICENSE-MIT)).
