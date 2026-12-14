# 18: The three tournament MVPs the awards table never carried

**Blocked by:** None (can start immediately)
**Status:** proposed

Tickets 18 and 19 implement `docs/specs/2026-11-22-mvps-outside-individual-achievements.md`
(C1–C5 here, C6–C11 in ticket 19, C12–C14 in both).

## What to build

A crawl of each admitted event's page **wikitext**, and a parser for the hand-written
`Tournament MVP` / `Finals MVP` tables that the wiki never puts into Cargo. Three
tournament MVPs are stated that way today and are missing from the dataset:

| Event | Heading | Player | Team (source string) |
|---|---|---|---|
| Worlds 2015 | `=== Tournament MVP ===` | `[[MaRin]]` | `{{team\|SK Telecom T1\|onlyimagelinked\|size=38px}}` |
| Worlds 2016 | `=== Tournament MVP ===` | `[[Faker]]` | `{{team\|SK Telecom T1\|onlyimagelinked\|size=38px}}` |
| MSI 2017 | `=== Finals MVP ===` | `[[Wolf (Lee Jae-wan)\|Wolf]]` | `{{team\|SKT\|onlyimagelinked\|size=38px}}` |

Each becomes one row in `data/curated/honours.jsonl`, the file ticket 03 of the
entity-enrichment series created, so a reader answers "who was MVP" from one file whatever
mechanism stated it.

The ticket also builds the report that makes the *absence* legible: one row per admitted
event saying what each mechanism returned (`individualAchievements`, `seriesMvp`, `gameMvp`,
`wikiTable`) and on which pages. That report is what turns "no MVP for Worlds 2018" from a
suspicion into data.

## Measured, before any of it

Every gap event was scanned with `generator=allpages` over its full subpage tree, and each
page's wikitext grepped for an awards heading and for `{{SeasonAward}}`:

| Event | subpages scanned | award headings found |
|---|---|---|
| Season 2 World Championship (2012) | 14 | none |
| Season 3 World Championship (2013) | 17 | none |
| Worlds 2015 | 28 | `Tournament MVP` on the event page, no `SeasonAward` |
| Worlds 2016 | 31 | `Tournament MVP` on the event page, no `SeasonAward` |
| Worlds 2018 | 42 | none |
| Worlds 2019 | 47 | `Individual Awards` (holds only `{{MVPStandings}}`), a **commented-out** empty `Finals MVP` row |
| Worlds 2020 | 44 | `Individual Awards` (holds only `{{MVPStandings}}`) |
| MSI 2017 | 50 | `Finals MVP` on the event page, no `SeasonAward` |
| MSI 2018 | 42 | `Individual Awards` — a hand-written `Player of the Series` table |
| MSI 2019 | 36 | `Individual Awards` + `MVP Standings` (per-game, from Cargo) |
| MSI 2021 | 17 | `Individual Awards` (holds only `{{MVPStandings}}`) |
| Mid-Season Cup 2020 | 10 | none (only `Player of the Game Standings`) |

Three observations the parser has to survive, all taken from the real bytes:

- **The link can be piped and the page name can carry a parenthetical**:
  `[[Wolf (Lee Jae-wan)|Wolf]]`. The player registry resolves the page name; the label is
  not the identity.
- **The team is a template, not a string**: `{{team|<name>|onlyimagelinked|size=38px}}`,
  with `SK Telecom T1` and `SKT` — two strings the team registry already resolves to one
  entity (`SKT T1`).
- **A row can state nothing at all**: Worlds 2019's `Finals MVP` row lives inside `<!--
  … -->` with an empty player (`|{{team||onlyimagelinked|size=38px}} [[]] |}`). Both the
  comment and the empty cell must yield no record — and an *uncommented* table with an
  empty player cell must fail instead, naming the page.

## Scope

- A second fetch endpoint in the crawl plan: `action=query&prop=revisions&rvslots=main`
  for the admitted events' overview pages (54 pages), cached and pinned like a Cargo
  payload. `EVENT_QUERY_FIELDS`-shaped, so `plan.test.ts`'s generated-equals-committed
  assertion covers it.
- `tools/dataset/normalize.ts`: a wikitable reader for the two headings, producing the
  same `SourceHonour` shape the `IndividualAchievements` reader produces.
- The declared constants the table cannot state: the two headings parsed, and
  `type: "Season Award"` for the scraped rows (spec C5, D10).
- `data/curated/mvp-sources.jsonl` + its schema — the per-event mechanism report (spec
  C1, S5) — and its entry in `OUTPUTS`, the dictionary and the guide.
- One `honours.jsonl` row per scraped table (3 rows), joining the 24 already there.

**Not in this ticket:** the MVP *columns* (ticket 19), any change to `MatchSchedule`, the
model's `fact_match_mvp`, or a normalised title vocabulary.

## Acceptance criteria

- [ ] The crawl plan carries a wikitext query per admitted event; a re-run against the
      committed cache sends zero requests.
- [ ] `honours.jsonl` gains exactly three rows — MaRin (Worlds 2015, `Tournament MVP`),
      Faker (Worlds 2016, `Tournament MVP`), Wolf (MSI 2017, `Finals MVP`) — each with the
      source page, the source's team string, the resolved `teamId`/`teamName` where the
      registry answers, and `type: "Season Award"` from a declared constant.
- [ ] The titles are the headings' words: `Tournament MVP` and `Finals MVP` are not
      normalised to `MVP`.
- [ ] Worlds 2019's commented-out row and any empty player cell produce no record; a table
      the parser cannot read a player from fails the build naming the page and the payload.
- [ ] A page with no awards table is read, reported as zeros, and is not a failure.
- [ ] `mvp-sources.jsonl` carries one row per admitted event (54), recomputed from the
      committed data by the invariant gate; it names the pages each mechanism was found on.
- [ ] Every new payload has a sidecar and a manifest pin; the README of provenance — the
      manifest's `file` path — resolves under `tools/dataset/fixtures/raw/`.
- [ ] `data/ATTRIBUTION.md`, `licenses/NOTICE.md` and `docs/dataset/using-the-dataset.md`
      state that the wikitext is Leaguepedia-derived CC BY-SA 3.0 content, alongside the
      Cargo tables.
- [ ] The curated dictionary, the DDL, the data guide and the model are regenerated;
      `build --check` and `model --check` are clean; two builds are byte-identical.
- [ ] Coverage reports are unchanged: an event with no MVP is enriched less, not
      incomplete.

## Validation

```bash
node tools/dataset/cli.ts build --check
node tools/dataset/cli.ts model --check
node --test tools/dataset/test/*.test.ts
```

Plus a real re-run of `plan` and the crawl for one event, to prove the wikitext payload is
addressable by the same cache key, and a hand read of the three rows against their pages.

## Decisions

- **Wikitext, not rendered HTML.** `action=parse` would need a second transport and a DOM
  parser, and the rendered form hides the million icons the table cells carry. (Spec D2.)
- **All 54 pages, not the 3 known ones.** A hand-listed fetch is the mistake ticket 16
  retired: a page that gains a table would be invisible. Cost: ~51 extra pages, about an
  hour at 75 s. (Spec C3, D3.)
- **Parse the headings, do not infer an award from `MVPStandings`.** The standings are a
  rendering of ticket 19's columns, and treating them as rows would double-count the same
  designation at a coarser grain. (Spec Non-goals.)
- **Comment stripping before parsing, not a special case for Worlds 2019.** One rule; the
  next half-written table then behaves like this one. (Spec D9.)
- **The type constant is declared, not guessed.** The table says nothing about a type, so
  the row carries `Season Award`, the value the source uses for the same awards, declared
  once beside the headings and reviewable in the rule file.
