# A list is read in place by buttons, and the URL follows

*2026-12-05, restating a decision of 2026-11-27*

## Context

A list's search, filters, sort and page live in the query string, so that a
list as it is being read stays a link. Loading the whole page for every page
turned and every filter picked cost a page each time, and a search had to wait
for a button.

This was decided on 2026-11-27 with the controls inside a list -- the pager,
the sort headers, the tabs and Clear -- as links. Each kept an `href` to the
page's URL for its state beside the action its click asked, and `koya.js`
left a click meant to open a new tab to the browser. Every such control so
carried two URLs for one state, and the admin UI is not meant to be read in
several tabs of one list.

## Decision

Searching, filtering, sorting and paging -- the content list, the media library,
the webhook log, the deploy log and a content's history -- are actions. Each
draws again the part of the page it changes, and names the page's own URL for
the new state in Nagi's `n-replace-url` header, which the page puts in place of
its URL as the answer is drawn.
The page's GET still reads that state from the query string, so a reload, a
bookmark or a shared link shows the same.

The controls inside a list are buttons that ask their action with `$get`; none
is a link.

A search goes as the typing stops (300 ms), a select as it is picked; there is no
button to apply them, and nothing is sent that would ask what was asked last.
The box and the selects sit outside what is drawn, so typing keeps its focus;
what they cannot see -- the count, the sort a header chose -- comes back beside
the list.

The URL is replaced, not pushed: the steps inside one list are not history
entries of their own.

## Consequences

The back button leaves the list for the page before it, not for the previous
filter. A page is not kept by the browser (`no-store`), so coming back to the
list asks the server for it at the URL it was left at, and it shows as it was
left.

A control holds one URL, its action's, and clicking it asks it in place; a
state of a list is opened in a new tab from the address bar, not from a
control.
