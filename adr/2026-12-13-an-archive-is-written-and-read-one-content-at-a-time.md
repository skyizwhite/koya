# An archive is written and read one content at a time

*2026-12-13, replacing the decision of 2026-09-25 that held `space.json` in
memory*

## Context

A space has no size limit, so whatever moves a space must not need memory that
grows with the space. It was decided on 2026-09-25 that infra writes and reads
the zip one entry at a time, but that `space.json` is held in memory whole. That
grows with the space: every content, every revision. An import refused a
`space.json` over 100 MB to stay within the heap, and an export had no such
guard.

A space of personal size breaks both. With contents of about 5 KB, each saved
20 times, a space of 1,000 contents exported with a 1.2 GB heap peak and gave a
107 MB `space.json`, which its own import refused. One of 3,000 contents ran the
2 GB heap out during the export, which stops the server.

## Decision

- The zip is written and read by infra, behind `ports/archives`. zippy copies an
  entry from its file and unpacks one on demand, a few kilobytes at a time.
- `space.json` is written to a file, and read from one, a content at a time.
  What is held in memory is what `space.json` holds besides its contents, one
  content with its revisions, and one media file.
- The use case makes each content's document and checks each content it
  imports, and it never sees a path or the JSON.
- An import checks what a content must not share with another, its id and its
  unique values, against the contents it has already written in its
  transaction.

## Consequences

The memory an export or an import needs grows with the largest content and its
history, not with the space.

`space.json` has no size limit of its own.

A content of an archive that breaks a rule is found while the import writes,
after the media files are written, so the import takes them away again with its
transaction.
