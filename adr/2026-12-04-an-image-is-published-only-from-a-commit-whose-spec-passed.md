# An image is published only from a commit whose spec passed

*2026-12-04*

## Context

The image workflow ran on its own on every push to `master` and every `v*`
tag, and the test suite did not run on tags at all. A release image was
therefore published after only its `/health` check, whether or not the spec
passed on its commit.

The image could have waited for the suite by being started when the CI
workflow finished, by running the suite itself, or by being called from CI.

## Decision

CI runs on `master` and on `v*` tags, and calls the image workflow only after
the test suite has passed on the same commit. The image workflow is not
started on its own.

## Consequences

- A commit whose spec fails publishes neither `edge` nor a release.
- The suite runs on every push to `master` and again on every `v*` tag, and a
  release waits for its own run.
- A tag pushed on a commit whose spec fails publishes nothing until a new tag
  is pushed on a fixed commit.
