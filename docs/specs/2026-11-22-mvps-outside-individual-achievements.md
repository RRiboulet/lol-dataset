# The MVPs the awards table never carried

Follows the dataset spec (`2026-11-12-lol-esports-dataset.md`) and the entity-enrichment
spec (`2026-11-21-champion-dates-team-shorts-player-honours.md`). It answers a question
that spec got wrong: its Non-goals said *"Per-game MVP or player-of-the-game markers: the
source does not carry them."* Measured on 2026-11-22, the source carries **692** of them,
and it carries three tournament MVPs in a form no Cargo query can reach.

## Objective

v1.2.0 ships 24 distinctions over 19 events from `IndividualAchievements`. An analyst
opening `honours.jsonl` today sees no Worlds MVP for 2015 (MaRin), 2016 (Faker) or
MSI 2017 (Wolf) — all three are stated on the wiki, in hand-written tables that never
enter a Cargo table — and no MVP at all for the editions whose only MVP evidence is the
per-game/per-series columns in `MatchSchedule` and `MatchScheduleGame`.

The gap matters because of what the two absences *mean*. A reader cannot tell "the source
never named an MVP here" from "this build failed to read one", and today one of those is
false: for 2015, 2016 and MSI 2017 the source does name one.

This spec decides where each kind of MVP lives in both layers, and keeps the dataset's
existing answer to "is it complete?" — it reports what the source states and never claims
an award list is complete.

## Current behavior

Measured live on 2026-11-22, against the 54 admitted events. Nothing here is inferred
from the source's documentation.

- **The tournament award table is one of three mechanisms.** `IndividualAchievements` is
  populated by `{{SeasonAward}}` invocations on a tournament page. Live, its per-event
  query returns rows for 19 of the 54 admitted events (24 rows), and **zero rows for the
  other 35**.
- **The wiki renders each event's MVP table from two other columns.**
  `Module:MVPStandings` — the template behind `{{MVPStandings|queryfrom=…}}` — joins
  `MatchSchedule.MVP` (`MS.MVP`) for a per-series award and `MatchScheduleGame.MVP`
  (`MSG.MVP`) for a per-game one, with `MS.MVPPoints`/`MSG.MVPPoints` beside them. The
  module's own comment says why there is no table to query instead: *"a better solution
  would maybe be to have a standalone table just for MVPs but that would add too much
  extra save time."*
- **Those columns are populated for events the award table is silent about.** Corpus-wide
  over the 54 admitted event pages: `MatchSchedule.MVP` holds **376 rows across 26
  pages**, `MatchScheduleGame.MVP` holds **316 rows across 14 pages**. Our crawl asks for
  neither: `MatchSchedule`'s committed field list has no `MVP`/`MVPPoints`, and
  `MatchScheduleGame` is not one of the tables we fetch.
- **Three events state a tournament MVP only as wikitext.** Scanning every subpage of
  each gap event (`generator=allpages`) and grepping for an awards heading found exactly
  three hand-written tables, all on the event overview page: Worlds 2015
  (`=== Tournament MVP ===`, `[[MaRin]]`, `{{team|SK Telecom T1|…}}`, KDA 4.4), Worlds
  2016 (`=== Tournament MVP ===`, `[[Faker]]`, KDA 3.65), MSI 2017
  (`=== Finals MVP ===`, `[[Wolf (Lee Jae-wan)|Wolf]]`, SKT). No `SeasonAward` invocation
  exists anywhere under those events.
- **The rest have no tournament award at all, only per-game/per-series MVPs.** Those
  events' `== Individual Awards ==` sections hold `{{MVPStandings}}` and nothing else.
  Worlds 2019 is the source's own answer: its `/Main Event` page carries a
  `'''Finals MVP'''` row **inside an HTML comment**, with an empty player
  (`|{{team||onlyimagelinked|size=38px}} [[]] |}-->`). The row was started and never
  filled.
- **Two events carry nothing.** Worlds 2012 (`Season 2 World Championship`, 14 subpages
  scanned) and Worlds 2013 (`Season 3 World Championship`, 17 subpages scanned): no
  `IndividualAchievements` row, no MVP column, no mention of an MVP. Also every WCG, IEM,
  Rift Rivals and IPL event.

The measurement, per gap event:

| Event | `IndividualAchievements` | series `MVP` | game `MVP` | wikitable |
|---|---|---|---|---|
| Worlds 2012 | 0 | 0 | 0 | — |
| Worlds 2013 | 0 | 0 | 0 | — |
| Worlds 2015 | 0 | 7 | 0 | `Tournament MVP` — MaRin |
| Worlds 2016 | 0 | 57 | 0 | `Tournament MVP` — Faker |
| Worlds 2018 | 0 | 0 | 119 | — |
| Worlds 2019 | 0 | 88 | 0 | commented-out, empty |
| Worlds 2020 | 0 | 35 | 0 | — |
| MSI 2017 | 0 | 0 | 0 | `Finals MVP` — Wolf |
| MSI 2018 | 0 | 3 | 0 | `Player of the Series` table |
| MSI 2019 | 0 | 1 | 55 | — |
| MSI 2021 | 0 | 0 | 14 | — |
| Mid-Season Cup 2020 | 0 | 0 | 24 | — |
| First Stand 2025 | 0 | 7 | 0 | — |
| First Stand 2026 | 0 | 13 | 45 | — |

The mechanisms coexist rather than replacing each other: Worlds 2023 states a
`Finals MVP` *and* 23 per-series rows, Worlds 2022 a `Finals MVP` and 21 per-game rows.
So neither mechanism is a legacy path to be skipped, and a reader given only one of them
sees a different dataset per era.

## Required behavior

Numbered so the tickets and tests can cite them. C1–C5 cover the wikitext scrape (ticket
18); C6–C11 the two MVP columns (ticket 19); C12–C14 both.

**C1 — The dataset says which mechanism each event's source uses.** A curated report
carries one row per admitted event with the number of rows found by each mechanism
(`individualAchievements`, `seriesMvp`, `gameMvp`, `wikiTable`) and the pages they were
found on. An event with nothing states zeros; the report is the evidence that an absence
is the source's, not the build's.

**C2 — A tournament MVP stated as a wiki table is a distinction.** The rows under
`Tournament MVP` and `Finals MVP` are scraped from the page's wikitext into the same
`honours.jsonl` grain as a `SeasonAward` row: player resolved through the player
registry, team carried as the source's string and resolved when the registry answers,
event decided by the event-page rule, the heading's own words as the title
(`Tournament MVP`, `Finals MVP` — never normalised to `MVP`), and the page it was stated
on as provenance.

**C3 — The scrape is computed, not hand-listed.** The wikitext fetch runs for **every**
admitted event, so a page that gains a table is picked up by a re-run and no page is
special-cased. A page with no such table yields no rows and is not a failure; the report
of C1 records that it was read.

**C4 — Markup that states nothing is not data.** A row whose player link is empty, or
that sits inside an HTML comment, is not emitted (Worlds 2019's half-written
`Finals MVP` row). The parser refuses a table it cannot read a player from and names the
page, rather than emitting a distinction with no player.

**C5 — The table states no award type, so the row carries the source's own vocabulary.**
The three scraped rows carry `type: "Season Award"` — the value the source assigns to the
same awards when it does state a type — declared as a constant in the rule file beside
the headings, not inferred per row. KDA and the champion list in those tables are not
distinctions and are not carried.

**C6 — A per-game MVP is an attribute of a player's game row.** `player-games.jsonl`
gains `mvp` (present and `true` only on the row the source designates) and `mvpPoints`
(the source's number where it states one). It rides the row the grain already has: one
row per game per player.

**C7 — A per-series MVP is an attribute of the match row.** `matches.jsonl` gains
`mvpPlayerId`, `mvpPlayerName` and `mvpPoints`, resolved through the player registry.

**C8 — An MVP names a participant, and a name that fits no participant stops the build.**
A per-game MVP whose player has no player-game row in that game fails the build and names
the game, the source string and the payload — the same way a duplicate champion in one
side's picks does. A per-series MVP resolves against the players in that series; the
build fails naming the match when the source's string is not one of them and not a
registry page.

**C9 — Points are carried verbatim, and absence is not zero.** `MVPPoints` is emitted
when the source states one and omitted when it does not; nothing derives a points total
or an MVP count. In the model's measures an absent number is `0` under the existing
convention, and the dictionary says so beside the column.

**C10 — The model carries the per-game MVP at the game grain.** `fact_player_game` gains
`is_mvp` (`1` on the designated row, `0` elsewhere) and `mvp_points` (the source's number,
`0` when it states none, under the existing measure convention). No new grain is
introduced for it, because the row it describes already exists.

**C11 — The model carries the per-series MVP at the match grain, as its own fact.**
A new `fact_match_mvp` holds one row per match that states an MVP, keyed by match, event,
date, player and team (unknown member `0` when the source states no team), with the
points as its measure. It is a sparse designation fact, the same shape as
`fact_player_honour`: a fact with no `game_key`, which the per-game cross-checks skip.

**C12 — Both new sources are provenance-pinned and tamper-reported.** Each new or
re-fetched payload has its sidecar and manifest pin, the manifest's `file` paths resolve
under the cache root, and the tamper report names the emitted files the new payloads
feed.

**C13 — The attribution and the documentation grow with the read.** The new Cargo table
and the wikitext fetch are named in `data/ATTRIBUTION.md`, `licenses/NOTICE.md` and
`docs/dataset/using-the-dataset.md` — the wikitext is Leaguepedia-derived CC BY-SA 3.0
content like every payload — and the per-table list stops saying "nine" where it counted
them.

**C14 — The gates stay honest.** Schemas keep `additionalProperties: false`, the curated
and model dictionaries, the DDL and the data documentation are regenerated by the build,
two builds from the same cache are byte-identical, and `build --check` and `model --check`
are clean. Coverage markers are **not** extended: an event with no MVP is enriched
less, not incomplete.

## Non-goals

- **A complete MVP history.** Worlds 2012, 2013 and the events in the table above with
  zero rows stay without an award. The dataset states what the source states, and no MVP
  is taken from Riot, a news article or memory to fill a gap.
- **Regional season MVP awards** (LCK/LPL/LEC splits, All-Pro of a regular season). The
  previous spec's boundary stands: the tournament's distinctions, decided by the event
  rule.
- **Normalising titles** into a vocabulary. `MVP`, `Finals MVP`, `Tournament MVP`,
  `Most Valuable Player` and `MSI MVP` stay five strings.
- **Derived aggregates.** Standings, "times MVP", MVP counts — the analyst's `GROUP BY`.
  `{{MVPStandings}}` is a rendering of C6/C7's rows and is deliberately not fetched.
- **KDA, champion lists, VODs or notes** from the wiki tables. Only the distinction.
- **The `MVPStandings` "Points" totals** as a season ranking.
- **Any re-crawl beyond these queries.** Registries, games, drafts and distinctions are
  read from the committed cache; this spec adds fetches and changes none of the old
  field lists except `MatchSchedule`'s.

## Constraints

- **The rate limit is 75 s between requests, measured, and a limiter outlasts 100 s.**
  The three fetches cost 54 wikitext pages + 54 `MatchScheduleGame` queries + 54 re-fetched
  `MatchSchedule` payloads = **162 requests, about 3½ hours**. That is a slow job, not a
  test, and the tickets say so rather than hiding it.
- **The field list is part of the cache key.** Widening `MatchSchedule` with
  `MVP,MVPPoints` orphans all 54 committed payloads: they are re-fetched and the old files
  removed, and the manifest, the plan test's expected queries and the fixtures move
  together. A normalizer change alone re-queries nothing.
- **The wikitext fetch is a second endpoint on the same source** (`action=query`,
  `prop=revisions`, not `cargoexport`). It is cached and pinned like every payload, so the
  cache's one-query-one-file resumability and the "a re-run sends zero requests" property
  both still hold.
- **Determinism** (parent R8): ordered ids, no fetch time inside the data.
- **Licence** (parent Constraints): CC BY-SA 3.0 obligations apply to the wikitext too.
- **Model conformance**: the new fact must pass the foreign-key, grain-uniqueness and
  rollup checks, which means the unknown member at key `0` absorbs an MVP with no team.
- **Toolchain**: Node runs the TypeScript directly; no build step, no typechecker.

## Design decisions

**D1 — Read two mechanisms and name the third.** The `SeasonAward` table stays the
tournament-award source; the hand-written tables are scraped; the two MVP columns are
crawled. The third case — an event with no award anywhere — is data, and C1's report is
what makes it legible. *Rejected*: transcribing MaRin/Faker/Wolf into a declared file.
Three rows are cheaper to declare, but a hand-written list of "the MVPs the wiki states in
prose" is exactly the hand-list ticket 16 retired, and it cannot detect a page that gains
a table later.

**D2 — Scrape wikitext, not rendered HTML.** The template-expanded page would need a
second transport and a DOM parser, and the tables' cells carry icons and links the
rendered form hides. The wikitext is what the source stores and what the cache can pin.
*Rejected*: `action=parse`.

**D3 — All 54 pages, not the 3 that have a table today.** C3 is the reason: a page that
gains a table after this lands would be invisible to a hand-listed fetch, and the ticket-16
lesson is that a rule applied to a hand-list looks complete over it. The cost is 51
newsletter-sized pages, about an hour.

**D4 — One `honours.jsonl` grain for every tournament award.** A distinction is
(player, event, title) whether the source stated it through a template or a table; a
separate file per mechanism would make the reader branch on provenance to answer "who was
MVP". The row already carries `sourcePage`, so provenance is not lost.

**D5 — Per-game MVP rides `player-games.jsonl`, per-series rides `matches.jsonl`.**
Both rows already exist at exactly those grains, so the MVP is an attribute, not a new
record. *Rejected*: a `mvps.jsonl` with a `scope: game|series` column, which would put two
grains in one file, break the line-per-record reading and force every consumer to branch.

**D6 — The model splits them by grain: `is_mvp` on `fact_player_game`, a new
`fact_match_mvp`.** The per-game designation describes a row that exists; the per-series
one has no game to hang on. *Rejected*: `mvp_player_key` on `dim_match`, which would make a
dimension carry a fact and a player foreign key; *rejected*: one sparse fact with both
`game_key` and `match_key`, where every row leaves one of them at the unknown member — a
grain that cannot be stated in one sentence.

**D7 — Widen `MatchSchedule` rather than adding a narrow second query.** The committed
payload is the record of what the source stated for that table; two field lists on one
table would make "the payload" ambiguous and leave the MVP columns in a payload the games'
queries do not read. The orphaned payloads are small — 57 rows for a big event — and the
re-fetch is already part of the 3½ hours. *Rejected*: `MatchSchedule` with
`MatchId,MVP,MVPPoints` only, which keeps the old payloads alive at the cost of a second
query per event and two answers to the same question.

**D8 — `fact_match_mvp` is a sparse designation fact, like `fact_player_honour`.**
Calculated columns are checked against the grain they describe, and the per-game
cross-checks that skip `fact_player_honour` skip this one for the same reason: a match MVP
is not a per-game measure.

**D9 — Commented markup is never parsed.** Worlds 2019's empty `Finals MVP` row is inside
`<!-- … -->`. Stripping comments before parsing is one line and states the rule once;
special-casing that page would leave the next half-written table to fail the build.

**D10 — The three scraped rows carry `type: "Season Award"`, declared once.** The source
states a type for the same awards elsewhere; inventing `Tournament Award` would be new
vocabulary in a column that until now carried the source's. *Rejected*: a `type` of
`wiki-table`, which describes the mechanism rather than the award.

## Test seams

The parent spec's seams carry this change; two narrow ones are added, both justified by a
source shape nothing else in the build parses.

- **S1 (primary) — `buildDataset` over fixtures.** Add a `MatchScheduleGame` fixture, a
  wikitext fixture page for each table shape, and re-record `MatchSchedule` with
  `MVP,MVPPoints`. Asserts C2, C3, C4, C5, C6, C7, C8, C9, C12 end to end and
  byte-identical output across two builds.
- **S2 (new, narrow) — the wikitable parser's shape table.** The three real tables as
  recorded, the piped link `[[Wolf (Lee Jae-wan)|Wolf]]`, the `{{team|…}}` template, the
  commented-out 2019 row, a page with no heading, and a table whose player cell is empty
  (which must fail, naming the page). Prior art: `honours.test.ts`'s normalizer cases.
- **S3 — Invariant and model gate over the committed data.** Every MVP's player, match and
  game resolve; `fact_match_mvp`'s grain is unique; `fact_player_game.is_mvp` is `1` on at
  most one player per game and `mvp_points` is set exactly where the source stated it; the
  regenerated dictionaries and DDL match the committed bytes; the coverage files are
  unchanged. Prior art: `invariants.test.ts`, `model.test.ts`, `dictionary.test.ts`.
- **S4 — the plan gains the queries.** `plan.test.ts` asserts that a generated query for an
  already-crawled event equals the committed plan — for the widened `MatchSchedule`, for
  `MatchScheduleGame`, and for the wikitext query — so none of the three can drift from
  what the crawl fetched.
- **S5 — the report is derived, not hand-written.** The per-event mechanism counts are
  recomputed from the committed curated data and must equal `mvp-sources.jsonl`, the way
  the coverage reports are recomputed today.

Rejected seam: a test of the wikitext fetch's HTTP handling. `fetch.test.ts` already
covers classification, backoff and caching, and the transport is the same.

## Acceptance criteria

- [ ] C1 — a per-event report states each mechanism's row count and pages; it is
      recomputed from the committed data by the gate.
- [ ] C2 — Worlds 2015, Worlds 2016 and MSI 2017 each carry their row in
      `honours.jsonl`, with the heading's words as the title, the source's team string,
      the resolved team where the registry answers, and the page as provenance.
- [ ] C3 — the wikitext fetch covers all 54 admitted events and a page with no table is
      read and reported as zero, not skipped.
- [ ] C4 — a commented-out row and an empty player cell produce no record; an unreadable
      table fails the build naming the page.
- [ ] C5 — the three scraped rows carry `type: "Season Award"` from a declared constant,
      and carry no KDA or champion list.
- [ ] C6 — every per-game MVP is a `true` on exactly one existing player-game row, and
      `mvpPoints` appears exactly where the source stated one.
- [ ] C7 — a per-series MVP resolves to a player id and is carried on the match row.
- [ ] C8 — a fixture MVP naming a non-participant fails the build, naming the game or
      match, the string and the payload.
- [ ] C9 — no MVP count, standing or total is emitted anywhere; an absent points value is
      absent in the curated layer.
- [ ] C10 — `fact_player_game.is_mvp` is `1` on at most one row per game and `0`
      elsewhere; `mvp_points` is the source's number.
- [ ] C11 — `fact_match_mvp` holds one row per match stating an MVP, its keys resolve,
      its grain is unique, and it is skipped by the per-game cross-checks.
- [ ] C12 — every new or re-fetched payload has a sidecar and a manifest pin, and the
      tamper report names the files they feed.
- [ ] C13 — `data/ATTRIBUTION.md`, `licenses/NOTICE.md` and the guide name
      `MatchScheduleGame` and the wikitext fetch, and no document still counts "nine"
      Cargo tables.
- [ ] C14 — both dictionaries, the DDL and the data documentation are regenerated in the
      same change; `build --check` and `model --check` are clean; two builds are
      byte-identical; the coverage reports are untouched.

## Verification

```bash
node tools/check.ts                                  # both suites, no network
node tools/dataset/cli.ts build --check              # curated bytes + manifest, offline
node tools/dataset/cli.ts model --check              # model, DDL, dictionary, offline
node --test tools/dataset/test/*.test.ts             # dataset suite alone while iterating
```

The crawls are verified the way ticket 16's was: a re-run issues zero requests for
already-cached queries, and the new payloads are pinned by hash rather than re-fetched by
the gate.

## Open assumptions

1. **The three wikitable MVPs are tournament awards, not finals-only ones.** Worlds 2015
   and 2016 head the table `Tournament MVP`; MSI 2017 heads it `Finals MVP`. The title is
   the heading's, so the rows read as the source words them, and the spec does not decide
   that MSI 2017's is the same award as Worlds 2015's. Risk: low — the title is data.
2. **`MatchScheduleGame.MVP` is the wiki's editorial "player of the game", not a Riot
   award.** The column name says `MVP`, the page headings say `Player of the Game` or
   `Player of the Series`, and the two granularities coexist inside one event (MSI 2019
   holds one series row and 55 game rows). The dataset states the source's designation;
   whether `is_mvp` is the right name for a column that may read as official is a naming
   decision, and `is_player_of_the_game` is the alternative. Risk: medium — a semantics
   question a reader will judge from the dictionary.
3. **`MVPPoints` is mostly absent.** It exists for the formats that scored MVPs (the 2020
   Mid-Season Cup, parts of LCK), and the 2018/2019 Worlds rows carry `1` per row. The
   dataset carries whatever is stated and derives nothing, so a points column that is
   `1` on most rows is honest but not informative. Risk: low.
4. **Coverage stays uneven by era and the dataset will say so.** Per-game MVPs begin in
   2018 in this corpus; 2015 and 2016 state per-series ones; 2012, 2013 and 2017 MSI have
   nothing but (for MSI 2017) the scraped table. Risk: low — an expectation-setting point,
   not an implementation one.
5. **The extra 3½ hours of crawl is worth it.** The wikitext fetch is the largest slice
   (54 pages) and buys the smallest number of rows (3). It is kept because the alternative
   is a hand-list, and because the same fetch is what proves the absence. If the cost is
   refused, ticket 18 is the one to trim — to the three measured pages, and the spec's C3
   would have to be withdrawn rather than quietly broken. Risk: medium.
6. **Naming.** `mvp-sources.jsonl` for the report, `fact_match_mvp` for the new fact,
   `is_mvp`/`mvp_points` for the per-game attributes. These are cheapest to change before
   the schemas exist. Risk: low.
