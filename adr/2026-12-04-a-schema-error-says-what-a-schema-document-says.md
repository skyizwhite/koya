# A schema error says what a schema document says

*2026-12-04*

## Context

A schema is checked in `koya-core`, by the server for a schema document sent as
JSON, which a TypeScript site writes, and by the Lisp SDK for a schema declared
in Lisp. Its errors were written in Lisp's terms: an option by its keyword
(`:MAX-LENGTH`), a value as Lisp prints it (`#<HASH-TABLE …>`, `#(1 "b")`, `T`).
A site that wrote `maxLength` in its schema document was told about something
it never wrote.

An error could be written in the terms of whoever declared the schema, which
needs each error to carry what it is about, field, option and value, for the
edge to word it; or in one set of terms for both.

## Decision

A schema error is written in the terms of a schema document, whichever way the
schema was declared: an option or a key by its name there (`maxLength`,
`customField`, `label`), and a value as JSON (`"z"`, `[1,"b"]`, `{"q":1}`,
`true`).

## Consequences

- A site and the Lisp SDK are told the same thing for the same mistake. A Lisp
  declaration's keyword and a document's name convert into each other without
  loss, so `maxLength` names `:max-length` unambiguously.
- A message is made where the check is, and does not depend on how the thread
  it runs on prints Lisp data.
- An empty list and false are both `nil` once read. A schema document's false
  where an option takes a list is refused while it is read, so a `nil` that
  reaches the option's check is written `[]`. A key a document leaves out is
  said to be missing.
- A mistake only Lisp can make, such as a webhook that is not
  `(webhook label url)`, is still described in Lisp's terms.
