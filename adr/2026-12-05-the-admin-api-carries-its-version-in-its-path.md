# The admin API carries its version in its path

*2026-12-05*

## Context

The delivery API is `/api/v1/…`, but the admin API was `/admin/api/…` with no
version. From 1.0.0 the admin API is kept within a major version
([compatibility.md](../docs/compatibility.md)). Without a version in its path, a
change that breaks it would have nowhere to go but a new major version of the
whole server, and a client could not tell from a path which admin API it
speaks. The alternative was to keep the path and say that the admin API is
versioned by the server's major version.

## Decision

The admin API is `/admin/api/v1/…`, as the delivery API is `/api/v1/…`: the
version is the first segment under the API's prefix, and the space the one
after it. The unversioned paths are not kept as aliases.

## Consequences

- An admin API that breaks `v1` can be served as `v2` beside it.
- The two APIs keep the same shape, and the guard reads a key's space from the
  same segment in both.
- The move breaks every client of the admin API once, before 1.0.0, when
  breaking it costs the least.
