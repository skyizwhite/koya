# koya.js takes what it works on in its calls

*2026-12-05, restating a decision of 2026-11-30*

## Context

A factory in `assets/js/koya.js` takes the strings the server gives it in its
call, by the names of its scope's constants, as `koya.repeater(rowUrl)`. That
was decided for factories alone. The other functions of `koya.js` that an
element calls read what they needed from the page themselves: the Quill editor
and the QR code their element's `data-*`, the selection the boxes marked
`data-bulk-item`, and the moving of rows the `data-row` and
`data-drag-handle` around the element that called, and a new image of a list
was filled in through its `data-media-name`. `koya.js` and the markup were so
bound by names that neither showed the other.

A server's string is now read by name in the markup
(`adr/2026-12-05-a-string-the-server-writes-is-a-data-attribute-read-by-name.md`),
which a function of `koya.js` can see only when the markup hands it over.

## Decision

`koya.js` reads no `data-*` attribute and finds no element by an attribute of
koya's. A function of it, a factory or any other, is handed in its call what it
works on:

- a string the server gives it, by the name it is read by, as
  `koya.mediaField(mediaId, mediaUrl, mediaAlt, mediaName)` or
  `koya.quill($el, quillFor)`; a list of them as one JSON attribute the markup
  parses, as `koya.bulk(JSON.parse(bulkIds))`;
- an element, as `$el` or a ref, as `koya.moveRow($refs.list, $el, -1)`, which
  moves the row of the list that holds the button.

What the markup decides from such a string is a method of the factory, as the
delete dialog's `confirmed()`, so the markup reads no constant itself to
decide. A part of the page that `koya.js` fills in after it is drawn, such as
an image added to a list, is a scope whose names its markup binds, and
`koya.js` sets those names.

## Consequences

- A function's parameters say what it needs, and the markup's call says where
  it comes from; renaming an attribute or reshaping markup changes the call
  beside it, not `koya.js`.
- An attribute a call names is always written: a name that is not there stops
  the expression with an error.
- What the server hands a part of the page is read in its markup as
  attributes.
