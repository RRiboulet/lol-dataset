# 19: Player-of-the-game MVPs from the match tables

**Blocked by:** 18 (both widen the crawl plan, the manifest and the attribution; landing
the second on the first's shape avoids two rewrites of the same three files)
**Status:** proposed

Tickets 18 and 19 implement `docs/specs/2026-11-22-mvps-outside-individual-achievements.md`
(C1 in 18 and here, C6–C11 here, C12–C14 in both).

## What to build

The two Cargo columns the wiki renders every per-game MVP table from, crawled and carried
at the grain each already has:

- `MatchScheduleGame.MVP` / `.MVPPoints` → `data/curated/player-games.jsonl` gains `mvp`
  and `mvpPoints`. The row is (`gameId`, `playerId`) and already exists: the MVP is an
  attribute, not a new record.
- `MatchSchedule.MVP` / `.MVPPoints` → `data/curated/matches.jsonl` gains `mvpPlayerId`,
  `mvpPlayerName` and `mvpPoints`.

The model follows the grain: `fact_player_game.is_mvp` / `.mvp_points`, and a new sparse
fact `fact_match_mvp` (one row per match that states an MVP, keyed by match, event, date,
player and team, with points as its measure) — the same shape as `fact_player_honour`,
including its absence of a `game_key`.

## Measured, before any of it

Corpus-wide over the 54 admitted event pages:

| Column | rows | pages |
|---|---|---|
| `MatchSchedule.MVP` (per series) | **376** | 26 |
| `MatchScheduleGame.MVP` (per game) | **316** | 14 |

Per gap event, the rows the dataset does not carry today:

| Event | series | game |
|---|---|---|
| Worlds 2018 | 0 | 119 |
| Worlds 2019 | 88 | 0 |
| Worlds 2020 | 35 | 0 |
| MSI 2018 | 3 | 0 |
| MSI 2019 | 1 | 55 |
| MSI 2021 | 0 | 14 |
| Mid-Season Cup 2020 | 0 | 24 |
| First Stand 2025 | 7 | 0 |
| First Stand 2026 | 13 | 45 |

Both columns also exist on events that already have a tournament award, so this is not a
gap-filling exercise: Worlds 2023 states a `Finals MVP` **and** 23 per-series MVPs;
Worlds 2022 a `Finals MVP` and 21 per-game ones. Neither mechanism is a legacy path.

`Module:MVPStandings` is the reason neither is fetched today: our `MatchSchedule` field
list stops before `MVP`, and `MatchScheduleGame` is not one of the tables the crawl asks
for. Its comment also settles that there is no standalone MVP table to read instead.

Two shapes the normalizer has to survive:

- **The two granularities coexist inside one event.** MSI 2019 holds 1 per-series row and
  55 per-game rows; a game MVP is not repeated on the series row and vice versa.
- **Points are usually absent.** `MVPPoints` is `1` on the 2018/2019 Worlds rows and is a
  real score only in formats that ranked MVPs (the 2020 Mid-Season Cup); most series rows
  state no number at all. Absence must stay absent in the curated layer.

## Scope

- `tools/dataset/plan.ts`: `MatchSchedule`'s field list gains `MVP,MVPPoints` (widening
  orphans all 54 committed payloads — they are re-fetched and the old files removed, with
  the manifest, the plan test's expected queries and the fixtures moved together), and
  `MatchScheduleGame` joins `EVENT_QUERY_FIELDS` with `OverviewPage,GameId,MatchId,MVP,MVPPoints`.
- `tools/dataset/normalize.ts` + `playerGames.ts`/`matches.ts`: carry the two designations,
  refusing one that names a non-participant.
- `data/curated/schema/player-game.schema.json`, `match.schema.json`: the new optional
  fields; regenerate the dictionary.
- `tools/dataset/model.ts`: `is_mvp`/`mvp_points` on `fact_player_game`; `fact_match_mvp` in
  `MODEL_TABLE_ORDER`, its DDL and the model dictionary.
- `data/ATTRIBUTION.md`, `licenses/NOTICE.md`, `docs/dataset/using-the-dataset.md`: the new
  table, and the count of Cargo tables read.
- `mvp-sources.jsonl` (ticket 18's report) gains the two `MVP` column counts it reports.

**Not in this ticket:** the wikitext tables (ticket 18), a standings/aggregate table, an
MVP counter, or a normalised title vocabulary.

## Acceptance criteria

- [ ] The crawl asks `MatchSchedule` for `MVP,MVPPoints` and crawls
      `MatchScheduleGame` per admitted event; a re-run against the committed cache sends
      zero requests.
- [ ] `player-games.jsonl` marks exactly the rows the source designates: at most one `mvp`
      per game, and that player is already a participant of that game.
- [ ] `matches.jsonl` carries the per-series MVP with a resolved `mvpPlayerId` or none;
      Worlds 2019's 88 rows across its Main Event and Play-In stages all land (57 + 31),
      and a match the source leaves without one keeps the field absent.
- [ ] A fixture MVP naming a player with no player-game row in that game fails the build,
      naming the game, the source string and the payload; a series MVP naming a
      non-participant fails naming the match.
- [ ] `mvpPoints` is present exactly where the source states one and absent elsewhere; no
      total, count or standing is emitted anywhere.
- [ ] `fact_player_game.is_mvp` is `1` on at most one row per game and `0` elsewhere;
      `mvp_points` carries the source's number under the measure convention.
- [ ] `fact_match_mvp` carries one row per match stating an MVP with match, event, date,
      player and team keys resolving (team `0` when the source states no team), its grain
      unique, and the per-game cross-checks skipping it by name.
- [ ] Every new or re-fetched payload has a sidecar and a manifest pin; the tamper report
      names the emitted files they feed.
- [ ] The curated and model dictionaries, the DDL and the data guide are regenerated; the
      coverage reports are unchanged; `build --check` and `model --check` are clean; two
      builds are byte-identical.

## Validation

```bash
node tools/dataset/cli.ts build --check
node tools/dataset/cli.ts model --check
node --test tools/dataset/test/*.test.ts
```

Plus a real crawl for two events (one per-series MVP shape, one per-game MVP shape) and a
hand read of the resulting rows against the wiki's rendered MVP table, which is the only
independent check that the columns mean what the headings say.

## Decisions

- **One designation per row, not a new file.** Both rows exist at exactly the MVP's grain,
  so the file-per-grain rule points at `player-games.jsonl` and `matches.jsonl`. A
  `mvps.jsonl` with a `scope` column would put two grains in one file. (Spec D5.)
- **Widen `MatchSchedule` rather than add a narrow second query.** The payload is the
  record of what the source stated for that table; two field lists would make "the payload"
  ambiguous. The orphaned bodies are ~57 rows per event. (Spec D7.)
- **`fact_match_mvp`, not a column on `dim_match`.** A dimension carrying a player foreign
  key and a stipulation would stop being a dimension. (Spec D6.)
- **Keep the name `mvp`.** The source column is `MVP` and the wiki's own template is
  `MVPStandings`; the dictionary is where the nuance lives — that this is the source's
  editorial *player of the game*, not a Riot award, and that the page headings vary
  between "Player of the Game", "Player of the Series" and "MVP". (Spec assumption 2.)
- **No `MVPStandings`-equivalent aggregate.** The standings are a `GROUP BY` over these
  rows, and the dataset never shipped a pre-aggregation. (Spec Non-goals.)
