# Webhooks

A space's webhooks are declared in its schema (`webhooks` in
[schema.md](schema.md#webhook)), which also says which addresses a webhook is
sent to. This page specifies what each one is sent.

- [Events](#events)
- [Deploys](#deploys)
- [Checking a call](#checking-a-call)
- [Delivery](#delivery)

## Events

Every webhook is POSTed **every event** of every model — or only the events its
`on` names, of the models its `only` names — and the payload says which.
`submit` is the exception: it is sent only to a webhook whose `on` names it, so
that what visitors send goes nowhere it was not meant for.

```json
{
  "space": "website",
  "model": "blog",
  "id": "k3x9m2qa7t0b",
  "event": "publish",
  "contents": { "old": null, "new": { … } }
}
```

| `event` | When | `old` / `new` |
|---|---|---|
| `publish` | a content is published, first time or again | the previous published data or `null` / the new |
| `unpublish` | a published content is taken off the delivery API | the published data / `null` |
| `delete` | a published content is deleted | the published data / `null` |
| `draft` | a draft is saved or created | the published data or `null` / the draft |
| `discard` | a draft is discarded, or saved back to the published data | the draft / the published data |
| `discard` | a content that is only a draft is deleted | the draft / `null` |
| `deploy` | a deploy changes what the delivery API serves of a model | `null` / `null` |
| `submit` | a site sends an inquiry to an `inquiry` model | `null` / the inquiry |

Each write to a content is sent as its kind, whether its model keeps a history
or not. Deleting a content
is sent as what it changes: `delete` when it was published, `discard` when it
was only a draft. A write that changes nothing sends nothing, and neither does
importing, duplicating or syncing a space. The bodies have the delivery API's shape
([openapi.yaml](openapi.yaml)); an inquiry's holds its fields, its `id`, its
`status` and `createdAt`, when it was received, and no `internal` field, which a
form does not send. A webhook whose `fields` names fields of the model is sent
only those of `old` and `new`, beside a content's `id` and times or an inquiry's
`id`, `status` and `createdAt` ([schema.md](schema.md#webhook)). `draft` and
`discard` change only a draft; the others change what the delivery API serves.
What to act on is up to the receiver.

## Deploys

A deploy is sent once for every model it changes the delivery API's answers of:
one renamed, removed or given another kind, or one with a
field renamed, removed or given another type. `id` is `null`, and `changes`
lists the changes to that model that change those answers, in the shape of a plan (see
[schema.md](schema.md#changes)). A removed model is sent to the
webhooks the deploy leaves that cover every model or that covered it until that
deploy, a webhook being the same one across it while its label is. A deploy that only adds, or changes options, sends
nothing, and neither does a plan. The delivery API serves nothing of an
`inquiry` model, so a deploy sends nothing for a model that was an `inquiry`
model before it and that it removes or leaves an `inquiry` model:

```json
{
  "space": "website",
  "model": "blog",
  "id": null,
  "event": "deploy",
  "contents": { "old": null, "new": null },
  "changes": [{ "op": "remove_field", "path": "blog.summary", "destructive": true, "description": "! - blog.summary (text)" }]
}
```

## Checking a call

Every call carries the space's webhook secret, from its **Auth Keys** page, in
`X-KOYA-WEBHOOK-KEY`; check it before acting:

```ts
// e.g. a Next.js route handler
import { revalidateTag } from "next/cache";

export async function POST(req: Request) {
  if (req.headers.get("x-koya-webhook-key") !== process.env.KOYA_WEBHOOK_SECRET) {
    return new Response("forbidden", { status: 403 });
  }
  const { model } = await req.json();
  revalidateTag(model);
  return new Response(null, { status: 204 });
}
```

A call's `User-Agent` is `koya`, naming no version.

## Delivery

Delivery is fire-and-forget: koya does not retry, and follows no redirect. A
redirect (`301`, `302`, `303`, `307` or `308`) is shown in the admin UI as a
failed call, with the address it pointed to, if it gave one, unless the receiver
is at a loopback or private address. Events arrive in no set order, even those of
two writes in a row, such as a `draft` and the `publish` after it; a receiver that
needs what a content is now reads it from the delivery API, or its draft from
the admin API, rather than from the order of its calls. A call whose answer,
body included, has not arrived 15 seconds after it began is given up, as one
that never arrived. What each call answered — its status and the first 4000
characters of its body, or the error when it never arrived — is kept for the
space's newest 20 deliveries and shown in the admin UI; the body only from a
public address (see [schema.md](schema.md#webhook)).
