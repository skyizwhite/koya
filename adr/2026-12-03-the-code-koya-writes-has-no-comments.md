# The code koya writes has no comments, and src and spec no docstrings

*2026-12-03, restating decisions of 2026-09-27, 2026-09-28 and 2026-10-02*

## Context

`src/` held about 650 lines of comments and 420 of docstrings, `spec/` about 70
and 25, and `assets/js/koya.js` about a hundred lines of comments. Some said
again what the lines below them did; others carried a constraint, a trap or a
reason. They had to change whenever the code did, nothing checked that they
had, and a reader could not tell a comment that was still true from one that
had gone stale.

## Decision

- `src/`, `spec/` and `assets/js/koya.js` have no comments, and `src/` and
  `spec/` no docstrings, the header of the generated `schema.sql` included.
- What the code must keep doing is a spec. In `spec/`, what a check means is
  said in its `testing` or `ok` description, which rove prints when it fails.
- A reason that neither the spec nor the code can carry, such as something that
  only happens in the saved executable, is an ADR.
- The one exception is the site's API: the symbols `koya-sdk` exports keep
  their docstrings, for a site's developer who reads them with `describe` at
  the REPL.
- The libraries beside `koya.js` (`nagi.min.js`, `quill.min.js`,
  `qrcode.min.js`) are kept as they are published, their headers included.

## Consequences

- What a spec says it checks is shown beside whether it held.
- A port's promise is what the specs of its callers require.
- `describe` and the editor show no docstrings for the server's functions.
- What the browser must keep doing has no spec to hold it, so a change to
  `koya.js` is checked in a browser before it is taken.
