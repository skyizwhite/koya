# koya.js takes the server's strings in its calls

*2026-12-05, restating a decision of 2026-11-30*

## Context

A factory in `assets/js/koya.js` takes the strings the server gives it in its
call, by the names of its scope's constants, as `koya.repeater(rowUrl)`. That
was decided for factories alone, and the other functions of `koya.js` that an
element calls, such as the one drawing a Quill editor or a QR code, read their
strings from the element's `data-*` themselves. A server's string is now read
only as a constant of a scope
(`adr/2026-12-05-a-string-the-server-writes-is-a-constant-of-a-scope.md`),
which a function of `koya.js` can see only when the markup hands it over.

## Decision

A string the server gives a function of `koya.js`, a factory or any other, is
handed to it in its call by the constant's name, as `koya.mediaField(mediaId,
mediaUrl, mediaAlt, mediaName)` or `koya.quill($el, quillFor)`. What the markup
decides from such a string is a method of the factory, as the delete dialog's
`confirmed()`, so the markup reads no constant itself to decide. `koya.js`
reads no `data-*` value; an attribute it finds elements by, such as
`data-row`, marks them and holds nothing.

## Consequences

- A function's parameters say what it needs, and it takes the element only when
  it uses the element itself.
- An attribute a call names is always written: a name the scope does not have
  stops the expression with an error.
- What the server hands a part of the page is read in its markup as
  attributes.
