# Architecture

**Document version:** 1.5 · **Author:** Raj Mars Marni

Polyclave runs on one Kubernetes cluster (DigitalOcean) with a managed PostgreSQL cluster on the private network. People reach it only over HTTPS through the Gateway; every service below the front ends is internal. Business logic lives in services of its own, each with its own database, and the front end holds no business rules ([ADR 0022](../adr/0022-service-boundaries.md)).

## Services and who calls whom

```mermaid
flowchart LR
  person["Person<br/>browser"] -->|HTTPS| gw["Gateway<br/>(public entry)"]
  gw --> web["council-web<br/>pages, session,<br/>backend for the front end"]
  gw --> kc["Keycloak<br/>sign-in"]
  gw --> site["website<br/>public pages at &lt;domain&gt;"]
  web -->|"LIBRARY_API_KEY"| lib["library<br/>folders, rules, places,<br/>tags, archive, saved briefs"]
  web -->|"COUNCIL_API_KEY"| council["council<br/>runs, seats, clerk,<br/>decision records"]
  web -->|"CATALOG_API_KEY"| cat["catalog<br/>models, prices, typical answers,<br/>estimates, budget"]
  council -->|"folder constraints<br/>file new records"| lib
  council -->|"estimate before a run<br/>report cost and counts"| cat
  council -->|"GATEWAY_KEY"| models["model gateway<br/>every provider call,<br/>keys, spend"]
  cat -->|"its own key:<br/>the model list"| models
  models --> prov["Model providers"]
  web -. "sign-in" .-> kc
  lib --- dbl[("library DB")]
  council --- dbc[("council DB")]
  cat --- dbk[("catalog DB")]
  models --- dbm[("litellm DB")]
```

Phase 7.0's folders moved from the council database to the library with `scripts/do/66-move-folders-to-library.sh`.

## What each service owns

| Service | Owns | Database | Address | Key it accepts |
| --- | --- | --- | --- | --- |
| `council-web` | pages, the session, the backend for the front end; no business rules | none | `council.<domain>` (public, signed in) | session cookie |
| `council` | runs, seats, the clerk, decision records | `council` | `council.council.svc:8000` | `COUNCIL_API_KEY` |
| `library` | folders and their rules, where records sit, tags, archive, saved briefs, saved councils, each person's look (density and theme) | `library` | `library.library.svc:8000` | `LIBRARY_API_KEY` |
| `catalog` | the models a council can use, prices, what each provider keeps (read from the gateway), typical answers, estimates, the month's budget | `catalog` | `catalog.catalog.svc:8000` | `CATALOG_API_KEY` |
| model gateway | every model call, app keys, monthly budgets; the one place for models and prices (`platform/charts/models/values.yaml`) | `litellm` | `litellm.models.svc:4000` | per-app gateway keys |
| Keycloak | people, groups, sign-in | `keycloak` | `auth.<domain>` (public; master realm never) | n/a |
| `website` | the public website's pages; no business logic, no data | none | `<domain>` (public); `www.<domain>` sends there | n/a |

The website's pages are not in this repository: they live in the private repository `polyclave/polyclave-website`, which Argo CD reads with a read-only deploy key and deploys on every change to its main branch ([ADR 0025](../adr/0025-public-website-on-the-platform.md)).

Each database has its own user, granted rights on that database only (`scripts/do/63-grant-db-access.sh`). Keys and database addresses are in encrypted secrets written by `scripts/do/61-write-secrets.sh`.

## A brief in a folder

```mermaid
sequenceDiagram
  participant B as Browser
  participant W as council-web
  participant L as library
  participant C as council
  participant K as catalog
  participant G as model gateway
  B->>W: brief, folder, seats and models picked
  W->>C: run (person from the session, folder, the pick)
  C->>L: constraints for this person and folder
  L-->>C: roles allowed, zero-retention, confidential
  C->>K: estimate for those seats and models
  K-->>C: about, at most, fits the month's budget? each model allowed here?
  C->>G: the brief, to the allowed seats only
  G-->>C: answers, then the clerk's summary
  C->>C: save the record with a copy of the rules
  C->>L: file the record (folder, tags, cost, verdict)
  C->>K: report the cost and each answer's tokens and time
  C-->>W: events as the seats answer
  W-->>B: the run, then the record
```

Scenarios ([ADR 0023](../adr/0023-scenarios-and-calls.md)) change only who answers and in what order inside the council service: Draft and check runs the check after the draft; a full council adds round 2 before the clerk. The person's calls on a record's points and the final decision are kept by the council with the record; the front end checks with the library that the person can see the record first.

## A list of records

1. The front end asks the library which record ids this person sees in this view (`/v1/selection`: a folder, Unfiled, all or the archive, and a tag).
2. It asks the council for those records' summaries (`POST /v1/runs/select`, with any search text).
3. It asks the library where each one sits (`/v1/placements/lookup`) and shows the cards.

A record the library has not been told about yet is shown nowhere. The council files any record it missed within five minutes.

## Rules that hold everywhere

- The person is always named by the front end from the signed-in session (`web:<username>`), never by the browser.
- Services are reached only inside the cluster, with their own key; a key for one service is refused by another.
- Prompt and answer text never reaches the logs; services log ids, counts, costs and times.
- Images are ours or mirrored and pinned under `ghcr.io/polyclave`.

## Document history

| Version | Date | Change |
| --- | --- | --- |
| 1.4 | 2026-12 | Phase 7.2 step 1: each person's look is kept by the library; the front end writes it on every page it serves (ADR 0024). |
| 1.3 | 2026-12 | Phase 7.1 step 3b-1: scenarios and the person's calls, inside the council service. |
| 1.2 | 2026-12 | Phase 7.1 step 3a: the seats and models a person picks travel with the brief; the catalog checks each model. |
| 1.1 | 2026-12 | Phase 7.1 step 2: the catalog service, its calls, and its part in a brief. |
| 1.0 | 2026-12 | First version: the services after Phase 7.1 step 1 (library service), how they call each other, a brief in a folder, a list of records. |
