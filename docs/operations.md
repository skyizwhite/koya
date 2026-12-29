# Running koya

How to run the koya server and keep it running: the image, its settings, what
it logs, its data, and upgrading it.

## The image

The image is `ghcr.io/skyizwhite/koya` for `linux/amd64` and `linux/arm64`.
`1` is the newest 1.x release, which an upgrade can follow without a change
that breaks anything (see [compatibility.md](compatibility.md)); `X.Y` follows
that minor version's patch releases, and `X.Y.Z` pins one release. `latest` is
the newest release of any major version, and moves to 2.0.0 when there is one.
`edge` follows `master`.

The server runs as the user `koya`, uid and gid 10001, not as root. A named
volume on `/data` is made with that owner; a directory of yours mounted on
`/data`, or for backups, has to be writable by uid 10001.

## Settings

| Variable | Required | Meaning |
|---|---|---|
| `KOYA_SECRET` | yes | the admin UI's login password, at least 32 characters. With a shorter one, or none, the server runs but logging in is off. Changing it logs out every browser |
| `KOYA_BASE_URL` | yes | the server's public http or https URL, e.g. `https://cms.example.com`: media URLs, the same-origin check, the Secure cookie flag and HSTS (sent only for an https URL) use it |
| `KOYA_PORT` | no | listen port, default `3100` |
| `KOYA_WORKERS` | no | how many requests are answered at once, a whole number of 1 or more, default `4`. More than the host's CPU cores gains nothing |
| `KOYA_DB_PATH`, `KOYA_MEDIA_DIR` | no | default `/data/koya.db` and `/data/media` |
| `KOYA_ENV` | no | `production` (default) hides error details; `dev` shows them |

Without `KOYA_BASE_URL`, or with a `KOYA_BASE_URL`, `KOYA_PORT` or
`KOYA_WORKERS` that is not what its row says, the server does not start.

## Logs

The server logs to standard output, a line per event, such as
`2026-11-21 09:00:00 [WARN ] <KOYA.AUTH>: a login was refused: wrong secret`.
It never writes a secret, a key, a session cookie, a one-time code, a webhook's
URL, or the query string of a request's URL or Referer, where a preview's
`draftKey` travels.

A webhook is named by its label, in which its URL is shown as `<url>`. One
deployed without a label has only that, so give each a label to tell them apart
in the log.

Besides errors, failures, its start and stop, and the migrations it applies, it
logs what an owner may look for afterwards:

- a login, a refused one, two-factor login turned on or off, a try to turn it
  off refused for its code, and every other session ended;
- a space created, deleted, duplicated, synced, exported or imported, and a
  schema deployed;
- an auth key created or deleted, by its kind, label and id, and a webhook
  secret rotated.

A change to a content, a media file or an inquiry has no line of its own.

A request is a line too, except for `GET /health`:

```
2026-11-21 09:00:00 [INFO ] <KOYA.ACCESS>: GET /api/v1/website/lists/blog 200 5120B 3.2ms "https://example.com/blog" "Mozilla/5.0"
```

It has the method, the path, the status, the size of the answer's body in
bytes, the time the server took to make the answer, the Referer and the
User-Agent, each of the last two `"-"` when the request has none. The client's
address is not in it: behind a reverse proxy the server sees only the proxy's,
and the proxy's own log has the client's.

## Health and stopping

The image declares `GET /health` as its `HEALTHCHECK`, and the server stops
cleanly on `docker stop`.

On an error it cannot carry on from, such as a database it cannot read or a
migration that fails, the server prints the error and a backtrace to standard
error and exits, rather than keep running in a state it cannot vouch for.
Starting it again is left to whatever runs it, so run it with a restart policy,
such as Docker's `--restart unless-stopped` or compose's
`restart: unless-stopped`. A migration that fails leaves the database
as it was before it, and fails again on every start until the cause is fixed.

## Data and backups

Mount a persistent volume on `/data`: it holds the database and the uploaded
media. Copying it while the server runs can lose the latest writes, so back it
up with `koya backup`, which copies the database whole as it is at one moment,
and the media with it, without stopping the server. Give the container a
directory of yours for backups, such as `-v /srv/koya-backups:/backups`, then:

```sh
docker exec koya koya backup /backups/2026-12-04
```

The backup is a new directory holding `koya.db` and `media/`; keep it wherever
your backups go. To put one back, stop the server, restore into its volume with
the image it runs, and start it again; `koya restore` refuses while a server
has the database open or when a newer koya took the backup, and one cut short
is finished by running it again:

```sh
docker stop koya
docker run --rm -v koya-data:/data -v /srv/koya-backups:/backups \
  ghcr.io/skyizwhite/koya:1 restore /backups/2026-12-04
docker start koya
```

`archives/`, beside the database (`/data/archives` by default), holds only an
export on its way out or an import on its way in, and a backup leaves it out.

## Losing the authenticator

Without the authenticator app behind two-factor login, nobody can log in, and
the admin UI cannot turn it off. Stop the server, turn two-factor login off
on its volume with the image it runs, and start it again:

```sh
docker stop koya
docker run --rm -v koya-data:/data ghcr.io/skyizwhite/koya:1 disable-two-factor
docker start koya
```

Then log in with `KOYA_SECRET` alone, and set two-factor login up again under
**Settings → Security**: until then the secret is all that protects the admin UI.

`koya disable-two-factor` refuses while a server has the database open or when
a newer koya has migrated it. It logs out every browser, and where two-factor
login is off already it changes nothing and succeeds. Everything else is kept,
[inquiry models](schema.md#inquiry-model) and their inquiries too, but a schema
that has one is not deployed, imported or duplicated until two-factor login is
on again.

## The admin UI's language

The admin UI is in English until another language is picked under **Settings →
General**. There are English and Japanese. The login page follows it, and the APIs,
the commands and the logs stay in English.

## Upgrading

The server logs its version when it starts, and `koya --version` prints it,
as `docker exec koya koya --version` does for a running one. The admin UI
shows it too, under **Settings → Info**, and says whether a newer release is out. To find
out, the server asks `github.com` when that page is opened, at most once a
minute, and never otherwise; where it cannot reach GitHub, the page says so and
nothing else changes.

To upgrade, first read the
notes of every [release](https://github.com/skyizwhite/koya/releases) since
the one you run:
each says what upgrading to it asks, such as a change to a site or to
koya-ts-sdk, and [compatibility.md](compatibility.md) says what a release
keeps. Then pull the new tag and start it on the same volume. Migrations
apply themselves when the server starts and only go forward. A server does not
start on a database a newer one has migrated: it logs the versions and exits
with 1. Releases before 0.26.0 do not check, so do not start one on it.

Releases before 0.26.0 ran as root, so a volume they made is root's. Upgrading
from one, give it to uid 10001 once, before starting the new image:

```sh
docker run --rm --user root --entrypoint chown -v koya-data:/data \
  ghcr.io/skyizwhite/koya:1 -R 10001:10001 /data
```

To go back, restore a [backup](#data-and-backups) taken before with
`koya restore` from the newer image, then start the older one; an older image
that ran as root still reads a volume uid 10001 owns.

## Moving a space

To move one space to another server, use **Export** in its menu on the spaces
page and **Import** on the new server's spaces page, whatever its size; its keys
come along, so the site's `.env` keeps working.

The archive holds the space's schema and the order of its models in the admin
UI, every content with its draft, history
and preview `draftKey`, every inquiry with its status and internal fields, its
media, its keys and its webhook secret. Its keys
are kept as hashes, but the webhook secret and the `draftKey`s are as they are,
and the inquiries hold what visitors sent, so keep an archive as you keep a
secret. A space with an inquiry model is imported only while two-factor login
is on ([schema.md](schema.md#inquiry-model)). Which koya imports it is in
[compatibility.md](compatibility.md#what-is-kept).

## Personal data

An [inquiry model](schema.md#inquiry-model) keeps what visitors send through
the site's form. That is personal data, which identifies the people who sent
it. Whoever uses an inquiry model checks which data protection laws apply to
them, and complies with those laws.

What visitors send is kept in each of these, and leaves with them:

- the database on `/data`, and every backup `koya backup` makes of it;
- an exported archive, and the server an archive is imported into;
- a space duplicated from it, or synced with it, which copies its inquiries;
- every receiver of a webhook whose `on` names `submit`
  ([webhooks.md](webhooks.md)), which gets each inquiry as it comes, without its
  internal fields, and with only the fields the webhook's `fields` names, if it
  names the model's;
- the answer to a plan or a deploy, which names each inquiry that does not fit
  a change by its label ([schema.md](schema.md#changes)), and wherever that
  answer is printed, such as a CI log.

Deleting an inquiry takes it out of the database only: a backup, an archive, a
copy or a receiver that already has it keeps it. Webhooks are part of the
schema, so whoever deploys it, with a management key or through the site's
code, decides where inquiries go from then on and sees the inquiries a plan
names; keep management keys as you keep the data.

What koya gives you for it:

- deleting an inquiry on its page, or a selection of them from the inquiry list;
- two-factor login, which a schema with an inquiry model needs
  ([schema.md](schema.md#inquiry-model));
- the inquiry key, which only sends inquiries and reads nothing.

What is the site's to do:

- keep spam out of the form, with bot protection or a limit on how often it
  sends, since koya takes every inquiry the inquiry key sends that fits the
  model;
- keep the inquiry key on the site's server, never in a page a browser loads.
