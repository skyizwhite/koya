# A media id belongs to its space

*2026-11-29*

## Context

A media id was unique across the server, while a content id
[belongs to its space](2026-10-11-a-content-id-belongs-to-its-space.md). So a
space duplicated for a second environment could not keep its source's media
ids: each copy took a new one, and every sync drew new ids again. A site built
from the copy before a sync then pointed at files the sync had deleted, and
caches keyed by URL started over at each sync. Every way to a media already
names its space: the admin API's route, the file's URL `/media/<space>/<id>.png`
and the media field, which holds an id of its own space.

## Decision

A media is identified by its space and its id. `media` is keyed by
`(space, id)`, and the same id may be used once in each space. A duplicate or a
sync keeps each media's id, so a copy's media fields hold the ids its source's
hold, and only the space in a rich text image's URL changes.

## Consequences

- A copy's media URLs stay the same from one sync to the next. A sync copies
  only the files the copy does not have yet: the file under an id does not
  change, as an upload always takes a new id.
- An id koya draws for an upload is checked against its own space only.
- An archive's media ids collide only with its own space's media, which an
  import into an empty space cannot hold.
