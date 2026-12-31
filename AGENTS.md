# Working on koya

koya is a small self-hosted headless CMS in Common Lisp: a server (admin UI,
delivery API, admin API, media) and a library a site uses to declare its schema
and read its content. Start with [README.md](README.md).

## Design decisions go in `adr/`

One decision per file, `adr/<date>-<title>.md`, in English, with Context,
Decision and Consequences. Record a choice among alternatives whose reason
someone would later ask for, and which would be costly to undo — not every
edit. An ADR records a decision about koya's design, inside and out: how the
server and the SDK are built and what they do, their data, their interfaces,
their licence and the image koya runs from. How koya is worked on gets no ADR:
CI and the release flow, the justfile and development tooling, and the rules
for how its code, spec, docs and ADRs are written, such as where a comment
goes. An ADR on `master` that this leaves out is deleted, and nothing replaces
it.

**An ADR records a design decision, not a work log.** A rename, a file or
package moved, a table of what went where, or a trick that works around a
library is a change, not a decision: git holds it. What the code must keep
doing, a limit or a rule of behaviour, is a spec, and what koya promises a site
is in `docs/`; neither is an ADR as well. Write what is decided, not how the
code got there.

**An ADR is not edited once it is on `master`, and it is replaced whole.** An
ADR that only the branch being worked on has added is still a draft: edit it,
rename it or delete it as the work goes. On `master`, only what it names that
its decision does not rest on — a file, a path, a package, a document or
another ADR — is changed, to follow a rename or a removal in the same change.
When a decision on `master` changes, write the new one, and write again, one
ADR each, whatever of the old ADR still holds; the new one's Context says what
the old decision was and why it no longer holds. Then delete the old ADR: git
keeps it.

What is true *now* is decided by the spec. What koya promises to a site and a
client is specified, from the spec, in openapi.yaml, schema.md and webhooks.md;
lisp-sdk.md describes the Lisp SDK, operations.md how to run the server, and
compatibility.md which of all that a release keeps. These are in `docs/`, whose
file names are lower case, and are edited freely.
Each of them, and README.md, says only what its reader sees or does, not how
koya does it inside: no tables, transactions or libraries, nor the order of
steps a reader cannot see. Such a thing is named only to say that a release does
not keep it, as compatibility.md does, or, in README.md, as what koya is built
with, such as SBCL and SQLite.
README.md is written for the people who use koya from a TypeScript site: it
sells koya as a headless CMS, not as Lisp, and does not put Lisp forward or
explain how to use koya from it.

## How a change is made

A change to Lisp code goes through cl-mcp, the Lisp process an agent has, from
the first failing spec to the last. The sections after this one say more of each
step. A change to `assets/js/koya.js` starts in `spec/js/` instead, and
`just spec-js` takes the place of `run-tests` and `just spec`. One with no code
in it, as to a document, starts at step 5.

1. **Start cl-mcp**: `fs-set-project-root` on the working tree, then
   `load-system` with `koya-spec`.
2. **Write the spec first**, and see it fail: `run-tests` on that spec file's
   system.
3. **Change the code** until the same `run-tests` passes. Lisp is edited by form,
   with `lisp-patch-form` for a part of one and `lisp-edit-form` for a whole one:
   neither writes a form whose parentheses do not balance, as an edit of the text
   can. Code is tried with `repl-eval` before it is written.
4. **Look at the admin UI** when the change shows there, with the server in
   cl-mcp and agent-browser.
5. **Bring `docs/` and `adr/` up to date** with what the spec now says and what
   was decided.
6. **Run `just spec`**, and `just spec slow` when the change calls for it. The
   hook `just install` sets up runs `just spec` and `just spec-js` at each
   commit.
7. **Have it reviewed**, as [Reviews](#reviews) says.

## The spec comes first

The spec is the tests in `spec/` (`koya-spec`), run with `just spec`, and a
change to what the code does starts as a spec that fails. The implementation is
written to pass it, and `docs/` follows what it says; nothing in the spec reads
`docs/`.

`spec/` mirrors `src/`: `core/`, `sdk/`, `server/` and `dev/`. Anything touching the
database uses an in-memory one, and the admin UI and both APIs are driven through
the app rather than by calling handlers. A setting changed for a whole file is
changed with `override`, and the file's `teardown` puts it back with
`restore-overrides`.

A check is added or kept only when it checks something no other check does.
Before a check is added or changed, it is weighed against the following, and a
check that meets any of them is left out:

- **It repeats a check.** Another check in the same layer already makes it,
  with the same kind of input and the same outcome.
- **It repeats a lower layer's check.** A lower layer's spec already makes it.
  The upper layer checks only what it adds, such as a status, a JSON shape or a
  guard, and each of these once.
- **It is subsumed.** Every check in it is made by another test.
- **It cannot fail.** It holds as long as the code loads.
- **It checks what is gone.** It only shows that a removed feature stays
  removed.
- **No caller brings its input.** Neither a request, stored data, an archive
  nor a site's ordinary use of the SDK can bring it.

A test that takes a quarter of a second or more, for instance because it waits
out a time, starts the server or reads the whole source, is marked `:slow`, as
in `(deftest (name :marks (:slow)) …)`. `just spec` leaves such tests out and
ends within ten seconds. Only when a change alters a test marked `:slow`, or the
code such a test covers, is `just spec slow` run too, which runs only those and
takes about half a minute. `just spec all` runs every test in one process, as CI
does.

Two of these started together after an edit both compile the same files, and one
can fail to load. Once one has run, nothing is left to compile, and they can run
side by side. cl-mcp compiles to a place of its own and does not collide with
them.

`assets/js/koya.js` has its spec in `spec/js/`, run with `just spec-js`: Mocha
and Chai in the browser of agent-browser, which is to be set up beforehand, with
no JavaScript runtime beside it. A change to what `koya.js` does starts there.
It runs with the real Nagi and answers its requests in place of the server, on
markup written in the spec: it checks what `koya.js` does, not the markup the
server draws. `spec/js/index.html` names the files that run, a new one included,
and `just spec-js` fails unless every test in them has run.

## The REPL is cl-mcp

`.mcp.json` starts [cl-mcp](https://github.com/cl-ai-project/cl-mcp) with the
libraries `qlfile.lock` pins, and gives an agent a Lisp process that stays
loaded. `just install` compiles it beforehand. An agent uses it to try code, to
see an error with its backtrace and to run the spec while working.

The spec is run in two ways, each for its own purpose:

- **Through cl-mcp, while working.** It is the faster one: nothing is loaded
  again but what was edited. A failure comes with its values. The process keeps
  what it was given: a function deleted from the source still answers, and a
  test that should fail can pass.
- **With `just spec`, before a commit.** It is the slower one: it starts a new
  process, which holds only what the source defines. It decides whether a
  change passes, and a pass through cl-mcp does not stand in for it.

Using cl-mcp:

- The first `load-system` of `koya-spec` takes about half a minute. A worktree
  gets a session of its own, opened in it after `just install`: a root moved
  there from another checkout still uses that one's `.env` and assets.
- `run-tests` with a spec file's system, as `koya-spec/server/web/app`, reloads
  what that spec depends on and runs that file, its `:slow` tests included. It
  cannot leave them out, so it is not used on the whole of `koya-spec`.
- A file under `web/pages`, `web/api` or `web/admin-api` is loaded by its route:
  after editing one, evaluate `(koya-server/web/app:install-routes)` before
  `run-tests`, which may otherwise run the old code.
- After a package or an exported symbol is moved, renamed or deleted, the process
  still has the old one, and `run-tests` can fail to load with a name conflict.
  `pool-kill-worker` gives a new process, to be loaded again as at the start; a
  server running in the old one ends with it.
- An edit made in the same second as the last compilation is not seen. When a
  result does not fit the source, save the file again and run it again.
- `repl-eval` binds `*print-circle*` to true, which puts `#1=` into rendered
  HTML. Bind it to `nil` around code that renders, and to run every quick test:
  `(let ((*print-circle* nil)) (rove:run :koya-spec :style :dot :marks '(not :slow)))`.

A change to the admin UI is looked at as it is made, with the server in cl-mcp
and agent-browser on its pages:

1. Give the server data of its own, since `.env`, read as koya loads, names the
   development database: set `KOYA_DB_PATH`, `KOYA_MEDIA_DIR`, `KOYA_PORT`,
   `KOYA_BASE_URL` and `KOYA_SECRET` with `(setf (uiop:getenv …) …)`, then
   evaluate `(koya-dev:start)` and log in with that secret. The server's log
   goes nowhere after `load-system`: to read it, send it to a file first, without
   colours, whose codes would hide its text from a search:

   ```lisp
   (org.shirakumo.verbose:output-here
    (open … :direction :output :if-exists :append :if-does-not-exist :create))
   (setf (org.shirakumo.verbose:ansi-colors
          (piping:find-place org.shirakumo.verbose:*global-controller* 'org.shirakumo.verbose:repl-faucet))
         nil)
   ```
2. Edit, run `just build` if a class is new or there is no `dist.css` yet, and
   evaluate `(koya-dev:reload)`. The server keeps running, on what it had when an
   edit does not load. Routes added and removed are included, and the login
   is kept; an action that was deleted stays until the process ends. A migration
   applies itself when the server starts: after adding one, `(koya-dev:stop)` and
   `(koya-dev:start)`.
3. Reload the page in agent-browser, and take a screenshot, read an element or
   work a control.
4. Before running the spec, `(koya-dev:stop)`: the specs take the process's
   database and settings while they run. They put the settings back, so
   `(koya-dev:start)` afterwards starts the same server again.

## Conventions

- **Tooling is REPL functions, not commands.** `koya-dev:start` / `stop` /
  `reload`, `koya-server:write-schema-snapshot`, and `koya-sdk:plan` / `deploy` / `pull` on
  the site's side. The justfile holds only what belongs to a shell.
- **Product settings live in the admin UI**, not in environment variables.
  Loaded from source, the server reads `./.env` for a variable the environment
  leaves unset or blank; a variable the environment sets keeps its value.
- Migrations are forward-only and apply themselves at startup. After adding one,
  run `(koya-server:write-schema-snapshot)` — a test fails while `schema.sql` is
  stale.
- **Each file is a package**: `koya-core`, `koya-sdk`, `koya-server`,
  `koya-dev` and `koya-spec` are package-inferred systems, so a file under `src/` or `spec/`
  is a package and its `:import-from`s are its dependencies.
- **The server depends inward**: `domain/` ← `usecases/` ← `infra/`, `web/`, `cli/`.
  A store keeps what a use case decided and decides nothing; a use case returns
  data and `web/` makes the JSON. `spec/server/layers.lisp` checks the
  direction.
- **The development server is `koya-dev`**, and `koya-server` is koya with the
  server the image runs. `koya-dev` uses only what the `koya-server` package
  exports, and `koya-server` does not use `koya-dev`. `spec/dev/layers.lisp`
  checks that `koya-dev` imports from no other package of koya, and
  `spec/server/layers.lisp` that `koya-server` does not import from `koya-dev`.
- **`web/lib/` is packaged by feature.**
- **A text the admin UI shows goes through `say`**, or `say-inline` when an
  element is among its values, as a whole English sentence, and gets its entry in
  each of `web/lib/dictionaries/`. An error an inner layer raises for the admin UI
  to show is a `text`, and `koya.js` is handed its sentences in `data-*`.
- **Guards are where things are mounted**, deny by default. A page or an action
  does nothing about who is asking; what is open says so with `public-path`.
- **A page answers GET; every change is a `defaction`.**
- **The admin UI's browser side is [Nagi](https://github.com/skyizwhite/nagi)**
  (`assets/js/nagi.min.js`), used through its
  [API](https://github.com/skyizwhite/nagi/blob/main/docs/api.md). It is taken
  as it is released and not changed here: what it does not do goes in
  `assets/js/koya.js`, or is asked of a Nagi release. Nagi runs an `n-*`
  attribute as code, so it holds only code written in the source: a value the
  server writes goes in a `data-*` attribute and is read by name, never through
  `$el.dataset`: an element's own in its own `n-on-*` and `n-bind-*`, or its
  scope's. `koya.js` reads no `data-*` and is handed what it works on in its
  calls: the server's strings as one object whose keys are the attributes'
  names, as `koya.uploader({ action, limit, limitMessage })`, and an element
  or a flag as an argument of its own, as `koya.quill($el, { input })`. A
  scope whose state starts from its attributes keeps it under a name of its
  own, as the media field's `media`, since Nagi refuses a name that both give
  the scope. Every form says its `method`. A form that sends its fields posts
  to its `action` and is sent by `$submit(e)`, so that a browser without
  JavaScript sends it to the same place and puts nothing typed in a URL.
  Another element's action URL is in `data-action`; another URL it asks, or
  each of several with none above the others, is named by its role, as the
  uploader's `redraw` and the importer's `begin`, `next` and `finish`.
- **A `defaction` is named by what it does**, as `delete-key`, without
  `-action`, and by another verb where that name is a use case its page
  imports, as `add-space` beside `create-space`.
- **`docs/openapi.yaml` changes with the API** — the TypeScript client is
  generated from it.
- **`koya-core`, `koya-sdk` and `docs/openapi.yaml` are MIT, `koya-server` and
  `koya-dev` are AGPL.** Moving a file across that line is a licensing change (see the ADR for
  which files). The server and the SDK share `koya-core` and do not use each
  other.
- **`src/`, `spec/`, `assets/js/koya.js` and `assets/style/global.css` have no
  comments, and `src/` and `spec/` no docstrings.** What the code must keep
  doing is a spec; why it is this way is an ADR. In `spec/`, what a check
  means goes in its `testing` or `ok` description. The one exception is the
  site's API, the symbols the `koya-sdk` package exports: they keep their
  docstrings for a site's developer at the REPL. That package names each of
  them, and a symbol exported only for the server or a spec stays in its own
  package.

## Release notes

A release is tagged `vX.Y.Z` and named `koya X.Y.Z`. Its notes are written in
English for whoever runs koya and the site that reads from it, and someone
upgrading across several releases reads each one, so every release answers the
same questions in the same place:

1. An opening paragraph with no heading: what the release changes, in a
   sentence or two. A release that fixes a security problem, or changes the
   licence of any of koya's files, says so here.
2. `## Upgrading`, always, with these three, each said even when the answer
   is none:
   - the image: "Pull `ghcr.io/skyizwhite/koya:X.Y.Z` (or `X`).";
   - the migrations, each by number with what it does to existing data, or
     "There is no migration.";
   - a site: whether its schema, its queries or its SDK have to change, naming
     the koya-ts-sdk version it needs, or "A site needs no change, and
     koya-ts-sdk stays at A.B.C." (koya-ts-sdk has versions of its own)
   What has to be done follows as numbered steps, in the order to do them,
   each change that would break something starting with a sentence in bold.
3. One section for each part that changed, in this order, leaving out the
   parts that did not: `## Schema`, `## Admin UI`, `## Delivery and Admin API`,
   `## Webhooks`, `## Lisp SDK`, `## Server`, `## Internals`. Each is a list of
   what changed, as one who uses that part sees it, in the present tense. A
   defect fixed goes in its part's section and says what was wrong. What
   `docs/` already specifies is linked, not written again.

## Reviews

A review checks a change and the code under review, which is what the change
adds or alters and what it needs to alter, for these points:

- **It does what was asked, and changes nothing else.** The issue's requirement
  is met, or the bug is gone. No behaviour it was not asked to change has
  changed, other than a defect it fixes and names, and shared code behaves as
  before for each of its callers.
- **Nothing is written twice or for nothing.** Code is shared only when it
  changes for the same reason, not because it looks alike.
- **Packages stay maintainable**: each holds together, keeps to its own
  layer's concepts, and depends on few others.
- **Work is not repeated or done for nothing.** Such work is removed. A change
  for speed that needs something harder to maintain, such as a cache, is made
  only when whoever proposes it measures what it saves and finds the saving
  worth what it needs.
- **What it changes has a spec.** The code under review is covered by `spec/`.
- **The spec covers both the normal and the error cases.**
- **`docs/` says what the spec now says.**
- **A defect found is not let pass.** A defect found in the code under review
  is fixed, even when things work as they are now.

### How a review goes

- A review is done by a subagent that did not write the change. It is given what
  was asked, what the user has decided and why, and what the change is for, and
  it reads the code and docs around the change.
- Whoever made the change weighs each finding against what was asked and who
  reads or uses the thing it is about, before acting on it. One that does not
  hold is set aside, with the reason.
- What a review finds outside the code under review is reported, not changed;
  it is changed only with the user's approval.
- Whoever says something can or cannot happen runs the code to show it.
- A review has no quota: when nothing meets the review's points, it reports
  nothing.
- The first review covers the whole change and reports, in that round,
  everything it finds, including the same problem elsewhere in the code under
  review.
- A review after fixes reviews the fixes: what the commits since the previous
  review add or alter, and what they need to alter. It is given the earlier
  findings and what was done with them, and checks that each fix does what its
  finding asked and meets the review's points. Code outside the fixes is not
  reviewed again, except for a defect in what it does. A finding that would
  undo an earlier fix names that finding and shows what it missed. A change
  that is not a fix is reviewed as a first review is.
- A fix is checked against the earlier findings before it is made, so that it
  brings none of them back.
- Acting on a finding that meets none of the review's points is optional. A
  matter of taste, such as how a message or a sentence is worded, that leaves
  what the code does, its speed and its upkeep as they are, may be taken or set
  aside, and does not keep reviewing going.
- A spec for a case no caller can reach, an input that neither a request,
  stored data, an archive nor a site's ordinary use of the SDK can bring, is
  optional too. A spec for malicious input is recommended, and optional.
- Reviewing ends when a review finds nothing that meets the review's points.
- A finding a review set aside is not taken up again without a new reason.
