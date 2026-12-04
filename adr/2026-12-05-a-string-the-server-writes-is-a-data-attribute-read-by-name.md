# A string the server writes is a data-* attribute, read by name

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

Nagi reads the `data-*` of a scope's element as names of the scope, and those
of any other element as names of that element's own `n-on-*` and `n-bind-*`,
without making it a scope. An element that needs a string of its own, such as
a link's URL, can so hold it and still send its requests, and keep its refs,
as one of the scope around it.

## Decision

An `n-*` attribute holds only code written in the source. A string the server
writes, such as a URL to ask or a question to confirm, is a `data-*` attribute
read by name, never through `$el.dataset`: an attribute of the element whose
own handler or binding reads it, or of a scope's element when the scope's
factory or several of its elements read it. An element is not made a scope to
hold a string.

## Consequences

- No string the server writes is ever run as code, whoever writes the markup.
- An expression reads the server's strings as names, as `$post(postUrl, e)`,
  the same way in a handler, a binding and the call of a factory.
- An element holding its own strings sends its requests from the scope around
  it, so they cut off and wait for the others of that scope as before, and its
  refs are that scope's.
- A string sits on the element that uses it: a handler reads the URL written
  beside it.
- A choice between fixed pieces of code, such as a factory called with `true`
  or `false`, is made by choosing between two strings in the source.
