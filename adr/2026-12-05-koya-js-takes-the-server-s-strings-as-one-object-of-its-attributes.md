# koya.js takes the server's strings as one object of its attributes

*2026-12-05*

## Context

A function of `assets/js/koya.js` that an element calls is handed in its call
what it works on, and reads no `data-*` attribute itself. The strings the
server gave it were handed one by one, in the order of its parameters, by the
names of the attributes they were read from, as
`koya.mediaField(mediaId, mediaUrl, mediaAlt, mediaName)`. A list was one JSON
attribute the markup parsed, as `koya.bulk(JSON.parse(bulkIds))`. A
function's parameters and its attributes were named apart, so a call matched
each attribute to its parameter by place. An attribute of a scope's element
could not be named as the scope's state either: Nagi refuses a name that the
element's `data-*` and the object of its `n-scope` both give the scope.

## Decision

`koya.js` reads no `data-*` attribute and finds no element by one. A function
of it is handed in its call what it works on:

- the strings the server gives it as one object, each attribute named as the
  parameter it is, so the call names each once, as
  `koya.uploader({ action, limit, limitMessage, redraw, search })` or
  `koya.mediaField({ id, url, alt, name })`;
- a list as the JSON string of one attribute, which the function parses, as
  `koya.bulk({ ids })`;
- an element or a value written in the source, as `$el`, a ref or `true`,
  before or after that object, as `koya.quill($el, { input })` or
  `koya.references({ model }, true)`.

A scope whose state starts from its strings keeps that state under a name of
its own, as the media field's `media`, so the attributes stay its constants.
What the markup decides from such a string is a method of the factory, as the
delete dialog's `confirmed()`. A part of the page that `koya.js` fills in after
it is drawn, such as an image added to a list, is a scope whose names its
markup binds, and `koya.js` sets those names.

## Consequences

- A function's parameters and the attributes that feed them have one name, and
  the call says which it takes; renaming one renames the other.
- An attribute a call names is always written: a name that is not there stops
  the expression with an error.
- A scope's state is read in its markup through the name that holds it, as
  `media.url`, never through the constant it started from.
