# The server is AGPL, and the core, the SDK and the API document are MIT

*2026-12-11, replacing the decision of 2026-09-27 that left the API document
under the AGPL*

## Context

koya is a server that others reach over the network. Under MIT anyone may run a
modified copy as a service without giving the changes back. The AGPL exists for
that case.

koya is also a library: a site loads `koya-sdk` into its own code to declare its
schema and read its content. Under the AGPL, that site could be read as a work
based on koya, and one served over the network would owe its own source. For a
headless CMS that would be a reason not to use it.

The decision of 2026-09-27 split the licences along the ASDF systems, and left
everything outside `koya-core` and `koya-sdk` under the AGPL, `docs/openapi.yaml`
included. A client is generated from that document: koya-ts-sdk, which is MIT,
copies it into its package and its descriptions into its generated code, and
anyone who generates a client of their own does the same. Under the AGPL such a
client could be read as a work based on the document, which puts the same doubt
on a site that uses it as the split was made to remove.

koya still has one author, so the licence can be changed without asking anyone.

## Decision

Two licences:

- `koya-core` and `koya-sdk` are MIT (`LICENSE-MIT`): `koya-core.asd`,
  `koya-sdk.asd`, `src/core/` and `src/sdk/`.
- `docs/openapi.yaml`, the document clients are generated from, is MIT as well.
- `koya-server`, and everything else in the repository, is under the AGPL v3.0
  or later (`LICENSE`).

The server uses `koya-core`. MIT code may be part of an AGPL work, so the split
needs nothing more. A site talks to the server over HTTP, which the AGPL does
not reach.

## Consequences

- Versions released before 2026-09-23 stay available under MIT, and
  `docs/openapi.yaml` of each release from then until this decision stays under
  the AGPL as released.
- Outside contributions come under the licence of the part they touch.
- Moving a file across the line is a licensing change as well as a code change.
  A file moved into `src/server/` becomes AGPL, and code the core, the SDK or the
  API document takes from the server needs the author's consent to become MIT.
- The other documents in `docs/` stay AGPL: a client is not generated from them.
