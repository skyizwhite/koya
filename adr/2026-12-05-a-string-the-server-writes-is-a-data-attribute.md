# A string the server writes is a data-* attribute

*2026-12-05*

## Context

The admin UI gave the server's strings to the browser in two ways. A factory
of `assets/js/koya.js` took them as `data-*` attributes of its scope's element,
read as constants of the scope. A handler's own code named them: the URL of a
request and the question asked before it were written into the `n-*` attribute
as JavaScript strings, with `js-string`.

Nagi runs an `n-*` attribute as code, so a string written into one is safe only
while every caller escapes it as JavaScript inside HTML; one that does not is a
script injected into the admin UI. A `data-*` attribute needs only the HTML
escaping every attribute gets, and Nagi's own guide puts the server's values
there.

## Decision

An `n-*` attribute holds only code written in the source. A string the server
writes, such as a URL to ask or a question to confirm, is a `data-*` attribute:
of the scope's element, read as a constant of its scope, or of the element whose
handler reads it, with `$el.dataset`.

## Consequences

- No string the server writes is ever run as code, whoever writes the markup.
- A handler and the attribute it reads are on the same element, as
  `data-post-url` beside the `n-on-submit` that posts to it.
- A choice between fixed pieces of code, such as a factory called with `true`
  or `false`, is made by choosing between two strings in the source.
