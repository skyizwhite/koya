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
- **Your contact form's inquiries, in the same place.** A site's server sends
  what its form receives, and you read it, give it a status and keep notes on it
  in the admin UI.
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
docker run -d --name koya --restart unless-stopped \
  -p 3100:3100 \
  -v koya-data:/data \
  -e KOYA_SECRET=<your secret> \
  -e KOYA_BASE_URL=http://localhost:3100 \
  ghcr.io/skyizwhite/koya:1
```

or, next to your site in a compose file, with `KOYA_SECRET=<your secret>` in the
`.env` beside it:

```yaml
services:
  koya:
    image: ghcr.io/skyizwhite/koya:1
    restart: unless-stopped
    ports: ["3100:3100"]
    volumes: ["koya-data:/data"]
    environment:
      KOYA_SECRET: ${KOYA_SECRET:?}
      KOYA_BASE_URL: http://localhost:3100
volumes:
  koya-data:
```

To have the login also ask for a one-time code from an authenticator app, set up
two-factor login on the admin UI's **Settings** page. A schema with an inquiry
model, which keeps what visitors send through a form, needs it; what keeping
that data asks of you is in [operations.md](docs/operations.md#personal-data).

The server's settings, its logs, how to back it up and how to upgrade it are in
[docs/operations.md](docs/operations.md).

### 2. Make a space and its keys

Open <http://localhost:3100>, log in with `KOYA_SECRET`, and make a **space** —
one per site, e.g. `website`. On its **Keys** page, make

- a **delivery key** (`koya_…`), which reads published content, and
- a **management key** (`koya_mgmt_…`), which deploys the schema and manages
  content. Keep it on the server side.
- an **inquiry key** (`koya_inq_…`), if your site has a contact form, which
  sends what the form receives. Keep it on the server side too.

```sh
# your site's .env
KOYA_URL=http://localhost:3100
KOYA_SPACE=website
KOYA_DELIVERY_KEY=koya_…
KOYA_MANAGEMENT_KEY=koya_mgmt_…
KOYA_INQUIRY_KEY=koya_inq_…
```

### 3. Define your models

```sh
npm install koya-ts-sdk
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

A `richtext` field comes back as the HTML that was saved, not sanitised. Before
rendering it as HTML, pass it through a sanitiser such as DOMPurify (see
[schema.md](docs/schema.md#content-values)).

A delivery key in the browser is visible to anyone who loads the page. Keep
draft keys on preview pages.

Writing content from code, uploading media and more are in the
[koya-ts-sdk README](https://github.com/skyizwhite/koya-ts-sdk#readme).

### 5. Revalidate on publish

koya calls the webhooks your schema declares when content is edited or
published, or a deploy changes what is served, so your site can revalidate or
rebuild. What each call carries and how to check it are
in [docs/webhooks.md](docs/webhooks.md).

### 6. Receive your contact form

An `inquiry` model keeps what a form sends. Add one to the schema's `models`,
with the statuses you follow it up by:

```ts
{
  name: "contact",
  kind: "inquiry",
  label: "email",
  statuses: [{ name: "New" }, { name: "Replied" }, { name: "Closed", archived: true }],
  fields: [
    { name: "name", type: "text", required: true },
    { name: "email", type: "text", required: true },
    { name: "message", type: "textarea", required: true },
    { name: "note", type: "textarea", internal: true }, // yours to fill in, not the form's
  ],
},
```

Your site's server receives the form, checks it as it would any form, spam
included, and sends it on:

```ts
import { createInquiryClient } from "koya-ts-sdk";

const inquiries = createInquiryClient<KoyaModels>({
  baseUrl: process.env.KOYA_URL!,
  space: process.env.KOYA_SPACE!,
  inquiryKey: process.env.KOYA_INQUIRY_KEY!,
});

await inquiries.submit("contact", { name, email, message });
```

The inquiries are listed on the model's page in the admin UI, and a webhook
whose `on` names `submit` is called with each one. Say beside the form what you
use what it asks for, and link your privacy policy: what keeping visitors' data
asks of you is in [operations.md](docs/operations.md#personal-data), and what an
inquiry model takes in [schema.md](docs/schema.md#inquiry-model).

## Documentation

| | |
|---|---|
| [koya-ts-sdk](https://github.com/skyizwhite/koya-ts-sdk) | the TypeScript client and the `koya` CLI |
| [docs/lisp-sdk.md](docs/lisp-sdk.md) | the Common Lisp SDK |
| [docs/schema.md](docs/schema.md) | models and fields, the rules content values meet, what a deploy changes |
| [docs/openapi.yaml](docs/openapi.yaml) | the delivery and admin APIs: queries, what comes back, errors, as an OpenAPI 3.1 document |
| [docs/webhooks.md](docs/webhooks.md) | what a webhook is sent: events, payloads, delivery |
| [docs/operations.md](docs/operations.md) | running the server: the image, its settings, logs, backups, upgrading, personal data |
| [docs/compatibility.md](docs/compatibility.md) | what a release keeps working, and what it may change |
| [Releases](https://github.com/skyizwhite/koya/releases) | what each release changes, and what to do to upgrade to it |

## License

- **The server** is under the [GNU Affero General Public License v3.0 or
  later](LICENSE): running a modified server for others means offering them its
  source, which the admin UI's settings page links to.
- **The SDKs** are under the MIT License, so a site that uses them is not bound
  by the AGPL: [koya-ts-sdk](https://github.com/skyizwhite/koya-ts-sdk), and the
  SDK files of this repository listed in
  [docs/lisp-sdk.md](docs/lisp-sdk.md#license) ([LICENSE-MIT](LICENSE-MIT)).
- **[docs/openapi.yaml](docs/openapi.yaml)** is under the MIT License too, so a
  client generated from it, such as koya-ts-sdk, can be.
