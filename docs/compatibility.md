# Compatibility

What a koya release keeps working for a site, its client and whoever runs the
server, and what it may change.

- [Versions](#versions)
- [What is kept](#what-is-kept)
- [What is not](#what-is-not)
- [What counts as compatible](#what-counts-as-compatible)
- [koya-ts-sdk](#koya-ts-sdk)
- [Going back](#going-back)

## Versions

From 1.0.0, koya follows [semantic versioning](https://semver.org): a 1.x
release breaks nothing this page keeps, and only a 2.0.0 may. Before 1.0.0, a
minor release may break it, and its notes say how to upgrade.

What `docs/` says is the promise. Behaviour that contradicts it is a defect,
and a 1.x release fixes it; behaviour it does not describe is not promised.

Every release, compatible or not, is recorded in its
[notes](https://github.com/skyizwhite/koya/releases), whose "Upgrading" section
says what upgrading to it asks. There is no other changelog.

## What is kept

**For a site:**

- the delivery API, `/api/v1/…`, and the admin API, `/admin/api/v1/…`: their
  paths, parameters, request bodies, answers, status codes and error codes, as
  [openapi.yaml](openapi.yaml) specifies them, and the headers their keys go
  in;
- webhooks: their events, payloads and the header their secret goes in, as
  [webhooks.md](webhooks.md) specifies them;
- the schema document, `koyaSchema: 1`, and the rules content values meet, as
  [schema.md](schema.md) specifies them: a schema that deploys on one 1.x
  deploys on every later 1.x and means the same;
- the Lisp SDK: the symbols the `koya-sdk` package exports, their arguments and
  what they return, as [lisp-sdk.md](lisp-sdk.md) describes them.

**In stored data:**

- media URLs, `{KOYA_BASE_URL}/media/{space}/{id}.{ext}`: a URL a 1.x gave out,
  which rich text and a site store, is served by every later 1.x for as long as
  the media is kept;
- a space's archive: one a 1.x exports imports into it and into every later
  1.x;
- a backup: one a 1.x takes with `koya backup` restores into it and into every
  later 1.x.

**For whoever runs the server**, as [operations.md](operations.md) describes
them:

- the image's name and tags, the commands it takes (`koya --version`,
  `koya backup`, `koya restore`, `koya disable-two-factor`) and `GET /health`;
- the environment variables, their names, meanings and defaults;
- the `/data` volume and what it holds, so that upgrading is pulling the new
  image and starting it on the same volume.

## What is not

- the admin UI's URLs, layout and markup; what `docs/` says it does is kept;
- the database's tables;
- the format of the server's log lines; what [operations.md](operations.md#logs)
  says a log never holds is kept;
- the wording of an error's `message`, which is for a person; a client goes by
  its status and `code`;
- anything of the Lisp systems that `koya-sdk` does not export, and every
  `koya-core` and `koya-server` package.

## What counts as compatible

A 1.x release may add, and a client is written to let it:

- a field in an answer, a webhook payload or a returned plist, which a client
  ignores when it does not know it;
- an optional parameter, an optional key in a request body or the schema
  document, or an optional keyword argument;
- an endpoint, a webhook event, an error `code`, a model kind, a key kind, a
  field type or an exported symbol; a receiver ignores an event it does not
  know, and a client takes an error `code` it does not know by its status. A
  model kind or a field type, and what an answer says only of it, such as a
  change a deploy makes to it, appear only in a space whose schema uses it;
- an environment variable with a default that keeps what came before.

It does not remove or rename any of what is kept, change its type or meaning,
make something optional required, or refuse what an earlier 1.x accepted,
unless `docs/` already said it is refused: answering as `docs/` says is the
defect fixed, as [above](#versions).

## koya-ts-sdk

[koya-ts-sdk](https://github.com/skyizwhite/koya-ts-sdk) has versions of its
own. Each release of it is generated from one koya release and works with that
koya and every later 1.x; a koya release whose site needs a newer koya-ts-sdk
names it in its notes.

## Going back

Migrations only go forward: a release from 0.26.0 on does not start on a
database a newer one has migrated, and going back means restoring a backup
taken before the upgrade (see [operations.md](operations.md#upgrading)). An
archive or a backup taken by a newer koya is not promised to go into an older
one.
