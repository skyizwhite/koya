# A factory reads the server's strings as constants of its scope

*2026-11-30*

## Context

A factory in `assets/js/koya.js` needs strings the server knows, such as a URL
to ask or a model's name. Written into its call as JavaScript strings, each one
would need escaping as JavaScript inside HTML, so the server writes them as
`data-*` attributes of the scope's element, which HTML escapes alone. Nagi
0.7.0 gave them only through `dataset`, so a factory took the element to read
them, though it often needed the element for nothing else. Nagi 0.8.0 makes the
`data-*` of a scope's element constants of its scope, read by name.

## Decision

A string the server gives a factory is a `data-*` attribute of the scope's
element (`data-picker-url`, `data-reference-model`, `data-row-url`,
`data-upload-*`, `data-import-*`, `data-media-*`, `data-confirm-phrase`), one
attribute for each string. A factory's methods read it as `this.<name>` and
the markup by its name. A factory whose state starts from such a string takes
the constant in its call, as the media field's `koya.mediaField(mediaId, mediaUrl, mediaAlt,
mediaName)`. The server writes a string as JavaScript, with `js-string`, only
where a handler's own code names it, as the URL of a request written by
`web/lib/binds`.

## Consequences

- A factory takes the element only when it uses the element itself.
- What the server hands a part of the page is read in its markup as
  attributes.
- `js-string` is used only in the code of handlers.
