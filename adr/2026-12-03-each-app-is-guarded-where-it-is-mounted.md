# Each app is guarded where it is mounted, and denies by default

*2026-12-03, restating decisions of 2026-09-27, 2026-10-01, 2026-10-03 and 2026-10-04*

## Context

Who may ask could be checked in each handler, or once where the handlers are
mounted. Checked in each handler, a page wrapped in `with-owner` or a delivery
route that began with `require-delivery-key` answered anyone when the call was
forgotten, and nothing would have noticed.

Some paths must still be reachable without a session, and how they are named
decides whether they can be found.

## Decision

- **Every app is guarded by a middleware where it is mounted**, and a route
  added later is covered without doing anything:
  - the pages by `pages-auth-middleware`, which sends a request without the
    owner's session to `/login?next=…`; a path that is no page is sent there
    too, so only the owner is told that it does not exist;
  - the actions by `actions-auth-middleware`, which answers a request that is
    not the admin UI's (`n-request`) with 400, one without the owner's session
    with 401 and a toast that links to the login page in a new tab, and a write
    from another origin with 403;
  - the admin API by `admin-auth-middleware`, which takes a management key;
  - the delivery API by `delivery-auth-middleware`, inside CORS, which takes a
    delivery key for the space its path names.
- **A handler does nothing about who is asking.** It checks only what it is
  about, such as whether the space or content it names exists.
- **What is open says so where it is defined**, with `public-path`. The list is
  by path, so that every guard reads the same list. Logging in is the only
  public action, because it is where a session comes from, and it still has to
  come from the admin UI on this origin.

## Consequences

- What is open can be found by looking for `public-path`.
- Whether a path exists is not something a visitor without a session or a key
  can find out: a path that is no route is refused as any other.
- An action asked after the session ended leaves the page as it is, so nothing
  typed is lost; the owner logs in in the other tab and asks again.
- A delivery API refusal carries CORS headers, since CORS is outside the guard.
