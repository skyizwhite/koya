# Running koya

How to run the koya server and keep it running: the image, its settings, what
it logs, its data, and upgrading it.

## The image

The image is `ghcr.io/skyizwhite/koya` for `linux/amd64` and `linux/arm64`:
`latest` and `X.Y.Z` / `X.Y` are releases, `edge` follows `master`.

## Settings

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

## Logs

The server logs to standard output, a line per event, such as
`2026-11-21 09:00:00 [WARN ] <KOYA.AUTH>: a login was refused: wrong secret`.
It never writes a secret, a key, a session cookie, a one-time code, a webhook's
URL, or the query string of a request's URL or Referer, where a preview's
`draftKey` travels.

## Health and stopping

The image declares `GET /health` as its `HEALTHCHECK`, and the server stops
cleanly on `docker stop`.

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
your backups go. Take one before [upgrading](#upgrading) too.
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
and a backup leaves it out.

## Upgrading

Read the notes of every [release](https://github.com/skyizwhite/koya/releases)
since the one you run, not only the newest: what a release asks of you is in
its own notes. From 0.5.0 on, each says under "Upgrading" whether it brings
migrations, and most also name the image tag and say whether a site or
koya-ts-sdk has to change.

Take a backup first, into a directory on the host: one written anywhere else in
the container is removed with it. The new image takes it from the running
server's volume, so the server needs neither the backups directory mounted nor
an image that has `koya backup`; if the server sets `KOYA_DB_PATH` or
`KOYA_MEDIA_DIR`, give the backup the same with `-e`. Then stop and remove the
old container and start the new image with the same options as before:

```sh
docker pull ghcr.io/skyizwhite/koya:X.Y.Z
docker run --rm --volumes-from koya -v /srv/koya-backups:/backups \
  ghcr.io/skyizwhite/koya:X.Y.Z backup /backups/before-X.Y.Z
docker stop koya && docker rm koya
docker run -d --name koya … ghcr.io/skyizwhite/koya:X.Y.Z
```

With compose, take the backup the same way, naming the service's container
(`docker compose ps` shows it) after `--volumes-from`, then change the tag and
run `docker compose up -d`.

Migrations apply themselves when the server starts and only go forward, so do
not start an older image on a database a newer one has opened. To go back, stop
the server, put the backup in place with `koya restore` from the newer image as
in [Data and backups](#data-and-backups), then start the older image.

## Moving a space

To move one space to another server, use **Export** on its page and **Import**
on the new server's spaces page, whatever its size; its keys come along, so the
site's `.env` keeps working.
