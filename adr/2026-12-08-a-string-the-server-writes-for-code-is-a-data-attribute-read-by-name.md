# A string the server writes for code is a data-* attribute, read by name

*2026-12-08, restating a decision of 2026-12-05*

## Context

A string the server writes, such as a URL to ask or a question to confirm, was
a `data-*` attribute read by name, never part of the code of an `n-*`
attribute. Nagi runs an `n-*` attribute as code, so a string written into one
is safe only while every caller escapes it as JavaScript inside HTML; one that
does not is a script injected into the admin UI. A `data-*` attribute needs
only the HTML escaping every attribute gets.

A form now posts to its own `action`, which Nagi's `$submit` reads
(`adr/2026-12-08-a-form-posts-to-its-action-and-another-element-asks-in-its-own-markup.md`):
the form's URL is a string the server writes that no code of koya's reads.

Nagi reads the `data-*` of a scope's element as names of the scope, and those
of any other element as names of that element's own `n-on-*` and `n-bind-*`,
without making it a scope.

## Decision

An `n-*` attribute holds only code written in the source. A string the server
writes for that code to read, such as a URL to ask or a question to confirm, is
a `data-*` attribute read by name, never through `$el.dataset`: an attribute of
the element whose own handler or binding reads it, or of a scope's element when
the scope's factory or several of its elements read it. An element is not made
a scope to hold a string. What HTML gives an attribute of its own, as a form's
`action`, is written there.

## Consequences

- No string the server writes is ever run as code, whoever writes the markup.
- An expression reads the server's strings as names, as `$post(action)`, the
  same way in a handler, a binding and the call of a factory.
- An element holding its own strings sends its requests from the scope around
  it, so they cut off and wait for the others of that scope as before, and its
  refs are that scope's.
- A string sits on the element that uses it: a handler reads the URL written
  beside it.
- A choice between fixed pieces of code, such as a factory called with `true`
  or `false`, is made by choosing between two strings in the source.
