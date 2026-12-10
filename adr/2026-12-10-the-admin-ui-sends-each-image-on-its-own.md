# The admin UI sends each image on its own

*2026-12-10, restating a decision of 2026-11-27*

## Context

The library and the media picker sent the images chosen together in one
request, so they could add up to no more than one upload, 20 MB, however many
there were. That limit is the request body limit, which holds for every request
on every path, signed in or not, on the disk and in memory. Raising it to let more
images go together would raise what anyone can make the server hold.

This was decided on 2026-11-27, when Nagi's `$post` gave nothing to wait on, so
`koya.uploader` sent the files with a fetch of its own, which wrote again the
header Nagi sends. Nagi 0.12.0's helpers return a promise that resolves once the
request is over, with what its `fetchdone` or `fetcherr` says, so the files are
sent with `$post` now. The rest of the decision holds.

## Decision

- The admin UI sends each image it is given in a request of its own, one after
  another, to one action, `upload-media`, which the library and the picker
  share. The action stores the one file it is sent and answers nothing to draw;
  a request of several files, or of none, is refused.
- `koya.uploader` in `koya.js` sends each with `$post` and waits for its answer
  before it sends the next. It does not send a file over the upload limit.
- How far the sending is shows in a dialog, as an import's does. When every file
  is added it closes and the toast says so. Otherwise it stays open and lists
  each file that was not added and why. A file the action refuses (413, 422)
  does not stop the rest; any other answer, or none, stops the sending, and the
  dialog says the rest were not sent.
- Once the sending ends, the part of the page that lists the files is asked for
  again for what its search box says: the library at its first page, or the
  picker's grid. The upload form is outside that part, so its dialog stays.
- The Admin API's upload still takes several files in one request, up to 20 MB
  in all; a client of it sends its own requests.

## Consequences

- Any number of images go at once, each up to 20 MB, and the request body limit
  stays 21 MB.
- Files added before a refusal or a stop stay added.
- After an upload the library is at its first page, where the new files are,
  rather than at the page it was on.
- A refusal's answer draws its toast, behind the dialog, as any answer does,
  and an answer that says the session has ended closes the dialog.
- Closing the dialog hides it and does not stop the sending; what was not added
  is then told in the toast, unless the answer that stopped the sending drew a
  toast of its own, which stays.
