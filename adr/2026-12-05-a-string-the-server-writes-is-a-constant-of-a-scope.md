# A string the server writes is a constant of a scope

*2026-12-05*

## Context

The admin UI gave the server's strings to the browser in two ways. A factory
of `assets/js/koya.js` took them as `data-*` attributes of its scope's element,
which Nagi makes constants of the scope, read by name. A handler's own code
named them: the URL of a request and the question asked before it were written
into the `n-*` attribute as JavaScript strings, with `js-string`.

Nagi runs an `n-*` attribute as code, so a string written into one is safe only
while every caller escapes it as JavaScript inside HTML; one that does not is a
script injected into the admin UI. A `data-*` attribute needs only the HTML
escaping every attribute gets, and Nagi's own guide puts the server's values
there.

Nagi reads the `data-*` of a scope's element as names, and those of any other
element only through `$el.dataset`. An element that needs a string of its own,
such as a link's URL, is often not a scope's element.

## Decision

An `n-*` attribute holds only code written in the source. A string the server
writes, such as a URL to ask or a question to confirm, is a `data-*` attribute
of a scope's element, read by name as a constant of that scope, and never
through `$el.dataset`. An element that needs a string of its own is a scope,
an `n-scope` with no value, holding it; a string a scope around it already
stands for, as the delete dialog stands for the one space it deletes, is a
constant of that scope instead.

## Consequences

- No string the server writes is ever run as code, whoever writes the markup.
- An expression reads the server's strings as names, as `$post(postUrl, e)`,
  the same way in a handler, a binding and the call of a factory.
- An element made a scope for its strings takes its own requests and its own
  refs: a ref that a scope around it reads is not put inside it, and a read
  that must cut off the reads of a scope around it is sent through that scope
  (`adr/2026-12-05-an-element-asks-with-get-and-post-written-on-it.md`).
- A choice between fixed pieces of code, such as a factory called with `true`
  or `false`, is made by choosing between two strings in the source.
