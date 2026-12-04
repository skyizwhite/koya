# A factory takes the server's strings in its call

*2026-12-05, restating a decision of 2026-11-30*

## Context

A factory in `assets/js/koya.js` needs strings the server knows, such as a URL
to ask or a model's name. They are `data-*` attributes of the scope's element
(`adr/2026-12-05-a-string-the-server-writes-is-a-data-attribute.md`), which
Nagi makes constants of the scope, read by name, the expression of `n-scope`
included.

A factory could read them as `this.<name>` in its methods, or take them in its
call. Read as `this.<name>`, where a value comes from is seen only by looking
at the element; taken in the call, the factory's parameters and the markup's
call both name what it needs.

## Decision

A string the server gives a factory is a `data-*` attribute of the scope's
element, one attribute for each string, and the factory takes it in its call by
the constant's name, as `koya.repeater(rowUrl)` or `koya.mediaField(mediaId,
mediaUrl, mediaAlt, mediaName)`. What the markup decides from such a string is
a method of the factory, as the delete dialog's `confirmed()`, so the markup
reads no constant itself.

## Consequences

- A factory's parameters say what it needs, and it takes the element only when
  it uses the element itself.
- An attribute a factory takes is always written: a constant the call names
  that its element does not have stops the scope from being made.
- What the server hands a part of the page is read in its markup as
  attributes.
