# Only the admin UI translates, and English is the key

*2026-12-27*

## Context

A text the admin UI shows can come from a page, from the browser's side of it, or
from an error raised far inside the server. The same errors are answered by the
delivery and admin APIs and printed by the commands and the logs, which are read
by programs and searched for by developers, and stay in English.

An error that is already a finished English sentence cannot be translated, since
the names and numbers in it are mixed with the words. An error that is translated
where it is raised would put the owner's language in an API's answer.

A text could be named by a key of its own, with English as one of the
dictionaries, or be its own key.

## Decision

- The English text in the source is the key, and each other language has one
  dictionary from English to it. A text without an entry is shown in English.
- An error keeps its English words and the values that go in them apart. Whatever
  answers it puts them together: the admin UI in the owner's language, everything
  else in English.
- A text is a whole sentence with places for its values, never put together from
  translated pieces, so a language can put the values in its own order.
- The browser's side holds no text. The server hands it the sentences, already
  translated.
- The dictionaries are read with cl-locale.

## Consequences

- A new text works before it is translated. No language, Japanese included, has to
  be complete, so an untranslated one shows only by being read in English.
- Changing an English text loses its translations until their entries are changed
  too.
- A new language is a dictionary and an entry in the list of languages.
- The answers of the APIs, the commands' output and the logs are the same in
  every language, and so is what is stored, such as the lines of a schema deploy.
  The changes between two schemas are written in the same notation wherever they
  are shown, the differences that keep a space from syncing included.
- What the rich text editor itself writes, such as the names of its headings, is
  its own and stays in English.
