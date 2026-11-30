# A factory takes the server's strings in its call

*2026-11-30*

## Context

A factory in `assets/js/koya.js` needs strings the server knows, such as a URL
to ask or a model's name. Written into its call as JavaScript strings, each one
would need escaping as JavaScript inside HTML, so the server writes them as
`data-*` attributes of the scope's element, which HTML escapes alone. Nagi
0.7.0 gave them only through `dataset`, so a factory took the element to read
them, though it often needed the element for nothing else. Nagi 0.8.0 makes the
`data-*` of a scope's element constants of its scope, read by name, and the
expression of `n-scope` reads them too.

A factory could read them as `this.<name>` in its methods, or take them in its
call. Read as `this.<name>`, where a value comes from is seen only by looking
at the element; taken in the call, the factory's parameters and the markup's
call both name what it needs.

## Decision

A string the server gives a factory is a `data-*` attribute of the scope's
element (`data-picker-url`, `data-reference-model`, `data-row-url`,
`data-upload-*`, `data-import-*`, `data-media-*`, `data-confirm-phrase`), one
attribute for each string, and the factory takes it in its call by the
constant's name, as `koya.repeater(rowUrl)` or `koya.mediaField(mediaId,
mediaUrl, mediaAlt, mediaName)`. What the markup decides from such a string is
a method of the factory, as the delete dialog's `confirmed()`, so the markup
reads no constant itself. The server writes a string as JavaScript, with
`js-string`, only where a handler's own code names it, as the URL of a request
written by `web/lib/binds`.

## Consequences

- A factory's parameters say what it needs, and it takes the element only when
  it uses the element itself.
- An attribute a factory takes is always written: a constant the call names
  that its element does not have stops the scope from being made.
- What the server hands a part of the page is read in its markup as
  attributes.
- `js-string` is used only in the code of handlers.
