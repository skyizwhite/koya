# A factory reads the server's strings from data-*

Superseded by adr/2026-11-30-a-factory-reads-the-server-s-strings-as-constants-of-its-scope.md

*2026-11-30*

## Context

A factory in `assets/js/koya.js` needs strings the server knows, such as a URL
to ask or a model's name. The server could write them into the call as
JavaScript strings or a JSON object, `koya.mediaPicker($el, "…")`, which needs
each one escaped as JavaScript inside HTML. It could instead write them as
`data-*` attributes of the scope's element, which HTML escapes alone, and the
factory reads them from `dataset`.

## Decision

A string the server gives a factory is a `data-*` attribute of the scope's
element, read by the factory from `dataset` (`data-picker-url`,
`data-reference-model`, `data-row-url`), one attribute for each string, as the
media field's `data-media-id`, `data-media-url`, `data-media-alt` and
`data-media-name`. The server writes a string as JavaScript, with `js-string`,
only where a handler's own code names it, as the URL of a request written by
`web/lib/binds`.

## Consequences

- A factory's call names only the element and values that are not strings.
- What the server hands a part of the page is read in its markup as
  attributes.
- `js-string` is used only in the code of handlers.
