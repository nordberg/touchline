# Touchline Implementation Roadmap (For Coding Agents)

This roadmap breaks Touchline into **20 surgical, single-topic tasks** across 6 phases. Every task is sized so a less complex model can complete it in **one cohesive diff** (1–3 files in a single package) without context overflow or cross-layer entanglement.

> **Before starting ANY task:** Read [`AGENTS.md`](../AGENTS.md) for Blood `v0.0.28` syntax rules and run `blood check --all-errors && blood test --all-reaching && blood lint` to confirm a green baseline.

---

## Dependency Graph

```mermaid
flowchart TD
    P0["Phase 0: Verified Workspace Skeleton (DONE)"]
    T11["1.1 Fixed-Point Math, Contracts & FinancialLedger"]
    T12["1.2 Full Player/Club Domain & Squad Registration Parser"]
    T13["1.3 Keyed SplitMix64 CRN Stream Hierarchy"]

    T21["2.1 Rich Trigger Predicates & ActiveMatchRoster"]
    T22["2.2 4x5 Spatial Zone Influence Projector"]
    T23["2.3 Possession Phase State Machine & Duel Math"]
    T24["2.4 Full 90-Min Match Loop, Half-Time Hook & Causal Proofs"]

    T31["3.1 Berger-Table 20-Club 38-Round Scheduler"]
    T32["3.2 Weekly Training, Fatigue, Injuries & Morale"]
    T33["3.3 Summer & Winter Transfer Clearing House"]
    T34["3.4 19 Deterministic Archetype Rival Policies"]
    T35["3.5 Full SeasonState Stepper & Tie-Breaker Table"]

    T41["4.1 Declarative 20-Club Scenario Tier Dataset Loader"]
    T42["4.2 Full-Season ManagerAgent Port & Trial Runner"]
    T43["4.3 Parallel 100-Season CRN Runner & Paired Bootstrap CI"]

    T51["5.1 Complete JSON Wire DTOs & 1-Shot Repair Protocol"]
    T52["5.2 OpenAI/Anthropic HTTP Adapter with Rate-Limiting"]
    T53["5.3 Wide-Event JSONL & Leaderboard Report Sinks"]

    T61["6.1 Live 100-Season Benchmark Monitor TUI"]
    T62["6.2 Interactive Human Manager TUI"]
    T63["6.3 CLI Subcommands & Policy Separation Calibration Gate"]

    P0 --> T11 --> T12
    P0 --> T13
    T12 --> T21 --> T22 --> T23 --> T24
    T13 --> T24
    T12 --> T31
    T12 --> T32
    T11 --> T33
    T12 --> T33
    T24 --> T34
    T31 --> T35
    T32 --> T35
    T33 --> T35
    T34 --> T35
    T35 --> T41 --> T42 --> T43
    T42 --> T51 --> T52
    T43 --> T53
    T43 --> T61
    T35 --> T62
    T52 --> T63
    T53 --> T63
    T61 --> T63
    T62 --> T63
```

---

## Phase 0: Verified Workspace Skeleton (Completed)

Already implemented and verified in the repository:
- `workspace.blood` pinning `toolchain: "0.0.28"` across `sim`, `bench`, `adapters`, and `touchline`.
- `packages/sim` (`caps: []`): core IDs, `Rating`/`Percentage`/`MatchMinute`/`PitchRow`/`PitchChannel` refinements, `VerifiedLineup` (`parse_lineup`), `VerifiedMatchPlan` (`parse_match_plan`), CRN `derive_fixture_rng`, `StandingRow`, and `std.Tape` property tests.
- `packages/bench` (`caps: []`): `ManagerAgent` & `TelemetrySink` narrow ports, `TrialWideEvent`, 100-trial smoke campaign runner.
- `packages/adapters`: private `@derive(std.Json)` wire decoder + `BaselineHeuristicAgent` layer.
- `packages/touchline`: `@derive(Copy, cli.Command)` CLI entry point building to `./bin/touchline`.

---

## Phase 1: Rich Domain Models & Boundary Parsers (`packages/sim`)

### Task 1.1 — Fixed-Point Math, Player Contracts & `FinancialLedger`
- **Role:** Domain (`caps: []`)
- **Depends On:** Phase 0
- **Files:** `packages/sim/src/finance.blood`, `packages/sim/src/finance_tests.blood` (`namespace sim.domain`)
- **Deliverables:**
  1. `pub type BasisPoints = u16 where self <= 10_000` + pure integer scaling helper `scale_bp(value: u32, bp: BasisPoints) -> u32`.
  2. `@derive(Copy, Eq, Ord, Show) pub struct MoneyEur { pub raw: i64 }`.
  3. `@derive(Copy, Eq, Show) pub enum SquadRole { StarPlayer, FirstTeam, SquadRotation, YouthProspect }`.
  4. `@derive(Copy, Eq, Show) pub struct Contract { pub player_id: PlayerId, pub weekly_wage: MoneyEur, pub years_remaining: u8, pub role: SquadRole, pub release_clause: Option<MoneyEur> }`.
  5. `pub struct FinancialLedger` sealed with `priv transfer_budget: MoneyEur`, `priv weekly_wage_cap: MoneyEur`, `priv contracts: Vec<Contract>`. Compute `current_weekly_wages()` by summing `contracts` (never cache total wages!).
  6. `pub fn reserve_transfer_funds(...)` returning a proof token or `fails { FinanceError }` (`InsufficientTransferBudget`, `WageCapExceeded`, `NegativeAmount`).
- **Invariants & Anti-Smells:** Zero `f32`/`f64`; `transfer_budget.raw >= 0` and `current_weekly_wages().raw <= weekly_wage_cap.raw` must hold after every transition.
- **Verification Gate:** Seeded `std.Tape` property test executing random sequences of contract additions, releases, and fee deductions, asserting ledger conservation and non-negative budget slack across all reachable states.

### Task 1.2 — Full Player Attributes, Card Tracking & `VerifiedClub` Parser
- **Role:** Domain (`caps: []`)
- **Depends On:** Task 1.1
- **Files:** `packages/sim/src/domain.blood`, `packages/sim/src/club.blood`, `packages/sim/src/club_tests.blood` (`namespace sim.domain`)
- **Deliverables:**
  1. Extend `Player` with `age: u8`, `composure: Rating`, `aerial: Rating`, `tactical_iq: Rating`, `yellow_cards_accumulated: u8`, and `preferred_foot: Foot` (`Left`, `Right`, `Either`).
  2. Define `pub struct VerifiedClub` with `priv id: ClubId`, `priv name: str`, `priv squad: Vec<Player>`, `priv ledger: FinancialLedger`, `priv tactical_cohesion: Percentage`.
  3. Implement `pub fn parse_club(raw: RawClubDraft) -> VerifiedClub fails { ClubParseError }` enforcing:
     - Squad size `18..=25` unique `PlayerId`s,
     - At least `2` players with `is_goalkeeper == true`,
     - Every squad player has exactly one matching `Contract` in `ledger`, and total wages fit `weekly_wage_cap`.
- **Invariants & Anti-Smells:** Do not store `squad_size` or `goalkeeper_count` fields; derive them from `squad`.
- **Verification Gate:** Unit + property tests verifying `parse_club` rejects 17-player squads, 26-player squads, 1-GK squads, duplicate IDs, and orphan contracts.

### Task 1.3 — Keyed SplitMix64 CRN Stream Hierarchy
- **Role:** Domain (`caps: []`)
- **Depends On:** Phase 0
- **Files:** `packages/sim/src/rng.blood`, `packages/sim/src/rng_tests.blood` (`namespace sim.rng`)
- **Deliverables:**
  1. `@derive(Copy, Eq, Ord, Hash, Show) pub enum StreamDomain { Fixture, TrainingInjury, TransferMarket, RivalDecision }`.
  2. `pub fn derive_stream(seed: sim.domain.SeasonSeed, trial_index: u32, domain: StreamDomain, entity_key: u64) -> std.rand.Rng` using distinct odd Weyl/SplitMix64 mixing constants per coordinate.
  3. Migrate `sim.match_engine.derive_fixture_rng` to delegate to `sim.rng.derive_stream(seed, trial_index, .Fixture, fixture_id.raw.to_u64())`.
- **Verification Gate:** Property test asserting determinism (`derive_stream(a) == derive_stream(a)`) and zero collision across distinct `(trial_index, domain, entity_key)` tuples over 1,000 sampled coordinates.

---

## Phase 2: Spatial 4×5 Match Engine & Declarative Triggers (`packages/sim`)

### Task 2.1 — Extended `TouchlineRule` Predicates & `ActiveMatchRoster`
- **Role:** Domain (`caps: []`)
- **Depends On:** Task 1.2
- **Files:** `packages/sim/src/tactics.blood`, `packages/sim/src/active_roster.blood`, `packages/sim/src/tactics_tests.blood` (`namespace sim.tactics`)
- **Deliverables:**
  1. Extend `TriggerCondition` with `red_card_filter: RedCardCondition` (`Any`, `TeamReduced`, `OpponentReduced`) and `stamina_below: Option<(sim.domain.PlayerId, sim.domain.Percentage)>`.
  2. Extend `TouchlineAction` with `SwapRoles { player_a: sim.domain.PlayerId, player_b: sim.domain.PlayerId }` and `RemoveSentOffSlot` rebalancing support.
  3. Implement `pub struct ActiveMatchRoster` (initialized from `VerifiedMatchPlan`), encapsulating live on-pitch slots (`10` down to `7` outfielders on red cards), live player stamina, active yellow/red cards, `subs_used: u8` (`<= 5`), `sub_windows_used: u8` (`<= 3`), and `fired_rules_mask: u8`.
  4. Implement `pub fn evaluate_triggers(mut roster: ActiveMatchRoster, minute: sim.domain.MatchMinute, score_diff: i8) -> u8` returning count of newly executed rules and recording skipped rules safely when a target starter already left the pitch.
- **Verification Gate:** Property tests proving `subs_used <= 5`, `sub_windows_used <= 3`, each rule bit fires at most once, and a sent-off player can never be substituted back onto the pitch.

### Task 2.2 — 4×5 Spatial Zone Influence Projector
- **Role:** Domain (`caps: []`)
- **Depends On:** Task 2.1
- **Files:** `packages/sim/src/spatial.blood`, `packages/sim/src/spatial_tests.blood` (`namespace sim.match_engine`)
- **Deliverables:**
  1. `@derive(Copy, Eq, Show) pub struct ZoneWeights { pub attack: [u32; 20], pub defend: [u32; 20], pub press: [u32; 20] }`.
  2. Pure stamina effectiveness curve `effective_rating(base: sim.domain.Rating, stamina: sim.domain.Percentage, morale: sim.domain.Percentage) -> u32` implementing the `< 50%` quadratic fatigue cliff.
  3. `pub fn project_zone_weights(roster: sim.tactics.ActiveMatchRoster, cohesion: sim.domain.Percentage) -> ZoneWeights` projecting each active player's attributes into their home `PitchZone` (60% weight) and 4-connected orthogonal neighbors (10% each), modulated by `OutfieldRole`, `PressRegime`, and `ChannelFocus`.
- **Verification Gate:** Property tests proving: (a) weights are strictly positive and bounded without overflow, (b) `LeftOverload` strictly increases `Channel 0..1` attack weight relative to `RightOverload` on symmetric squads, and (c) dropping a player's stamina from `85` to `20` strictly decreases their zone `press` weight.

### Task 2.3 — Possession Phase State Machine & Duel Resolution
- **Role:** Domain (`caps: []`)
- **Depends On:** Task 2.2
- **Files:** `packages/sim/src/possession.blood`, `packages/sim/src/possession_tests.blood` (`namespace sim.match_engine`)
- **Deliverables:**
  1. `@derive(Copy, Eq, Show) pub enum PossessionPhase { BuildUp, Progression, FinalThird, BoxCreation, HighTurnover, TransitionCounter, SetPiece }`.
  2. `@derive(Copy, Eq, Show) pub enum PossessionOutcome { Goal { scorer: sim.domain.PlayerId, xg_milli: u32 }, SavedOrMissed { shooter: sim.domain.PlayerId, xg_milli: u32 }, Turnover { at_zone: sim.domain.PitchZone }, FoulStoppage { card: CardOutcome, injured: Option<sim.domain.PlayerId> }, DeadBall }`.
  3. `pub fn step_possession(att: ZoneWeights, def: ZoneWeights, att_profile: sim.tactics.TacticalProfile, def_profile: sim.tactics.TacticalProfile, gk_rating: sim.domain.Rating, mut rng: std.rand.Rng) -> PossessionOutcome` using a bounded stateful `loop` (`max_steps <= 8` zone hops per possession—zero unbounded recursion!).
- **Verification Gate:** Property tests over 1,000 random `ZoneWeights` pairs verifying `step_possession` always terminates in `<= 8` hops, `xg_milli <= 990` per single shot, and `VerticalCounter` vs `HighPress` yields higher `TransitionCounter` box entries than `PatientPossession` vs `LowBlock`.

### Task 2.4 — Full 90-Minute Match Simulator, Half-Time Revision & Causal Proof Suite
- **Role:** Domain (`caps: []`)
- **Depends On:** Task 1.3, Task 2.3
- **Files:** `packages/sim/src/match_engine.blood`, `packages/sim/src/match_engine_tests.blood` (`namespace sim.match_engine`)
- **Deliverables:**
  1. `pub struct HalfTimeTelemetry` (zone possession shares, turnovers by row, xG, stamina/cards snapshot at Minute 45) and `pub struct VerifiedHalfTimePlan` (`parse_half_time_plan` against Minute-45 `ActiveMatchRoster`; half-time subs consume 0 of the 3 in-play stoppage windows per IFAB rules!).
  2. Replace the Phase-0 placeholder body in `simulate_fixture` with the full two-half possession loop:
     - Drains stamina per possession according to `PressRegime` and `ProgressionStyle`,
     - Evaluates `evaluate_triggers` after each possession,
     - Applies yellow/second-yellow/direct-red cards and in-match injuries,
     - Supports optional half-time plan callback (`Option<HalfTimePlan>`),
     - Emits a rich `MatchReport` (`MatchSummary` + player minutes, stamina deltas, cards, injuries, and trigger execution trace).
- **Verification Gate (Causal Calibration Suite):**
  - 200-seed paired tests proving:
    1. Fresh squad (`stamina = 95`) achieves significantly higher mean points than fatigued squad (`stamina = 35`) of identical ratings.
    2. Squad with a Minute-60 stamina-replacement `TouchlineRule` outperforms identical 90-minute `CounterPress` squad with 0 subs.
    3. `LeftOverload` against a `defending = 45` right-back generates higher `xg_milli` than `RightOverload` against a `defending = 90` left-back.

---

## Phase 3: 38-Round European Season, Training, Morale & Transfers (`packages/sim`)

### Task 3.1 — Berger-Table 20-Club Double Round-Robin Scheduler
- **Role:** Domain (`caps: []`)
- **Depends On:** Task 1.2
- **Files:** `packages/sim/src/schedule.blood`, `packages/sim/src/schedule_tests.blood` (`namespace sim.season`)
- **Deliverables:**
  1. `@derive(Copy, Eq, Show) pub struct Fixture { pub id: sim.domain.FixtureId, pub round: u8, pub home: sim.domain.ClubId, pub away: sim.domain.ClubId }`.
  2. `pub fn generate_double_round_robin(clubs: [sim.domain.ClubId; 20], seed: sim.domain.SeasonSeed) -> [Fixture; 380]` using canonical circle/Berger pairing with seeded club-slot permutation and mirrored second half (Rounds 20..38 swap home/away).
- **Verification Gate:** Structural test proving across multiple seeds: exactly 38 rounds of 10 fixtures, zero self-matches (`home != away`), every club plays once per round, and every ordered pair `(A, B)` with `A != B` occurs as `(home: A, away: B)` exactly once across the 380 fixtures.

### Task 3.2 — Weekly Training Microcycle, Injury Recovery & Morale Engine
- **Role:** Domain (`caps: []`)
- **Depends On:** Task 1.2
- **Files:** `packages/sim/src/training.blood`, `packages/sim/src/training_tests.blood` (`namespace sim.season`)
- **Deliverables:**
  1. `TrainingFocus` (`TacticalCohesion`, `PhysicalConditioning`, `AttackingPatterns`, `DefensiveShape`, `ActiveRecovery`) and `TrainingIntensity` (`Low`, `Standard`, `High`).
  2. `VerifiedWeeklyDirective` + `parse_weekly_directive(club: sim.domain.VerifiedClub, raw: RawWeeklyDirective) -> VerifiedWeeklyDirective fails { WeeklyParseError }`.
  3. `pub fn apply_weekly_training(mut club: sim.domain.VerifiedClub, directive: VerifiedWeeklyDirective, minutes_played_last_round: [(sim.domain.PlayerId, u8)], mut rng: std.rand.Rng)`:
     - Updates player `stamina` (recovery vs training load), `tactical_cohesion`, injury countdowns, and new training injury rolls (`High` intensity on `< 55` stamina starters spikes soft-tissue hazard),
     - Updates player `morale` based on match result + `SquadRole` playing-time expectations (`StarPlayer` benched 3 straight weeks when fit loses morale).
- **Verification Gate:** Property tests ensuring `stamina`, `morale`, and `tactical_cohesion` always stay within `Percentage` (`0..=100`) and `ActiveRecovery` strictly recovers more stamina than `High` intensity conditioning.

### Task 3.3 — Summer & Winter Transfer Window Clearing House
- **Role:** Domain (`caps: []`)
- **Depends On:** Task 1.1, Task 1.2
- **Files:** `packages/sim/src/transfers.blood`, `packages/sim/src/transfers_tests.blood` (`namespace sim.season`)
- **Deliverables:**
  1. `TransferMarketPool` holding transfer-listed, loan-available, and out-of-contract players plus club valuations.
  2. `VerifiedTransferOrder` (`BidForPlayer`, `ListForSale`, `ReleaseOrSell`, `RenewContract`) + `parse_transfer_orders(phase: SeasonPhase, club: sim.domain.VerifiedClub, orders: Vec<RawTransferOrder>) -> Vec<VerifiedTransferOrder> fails { TransferParseError }` (fails immediately with `WindowClosed` if `phase` is `MatchWeek` or `Completed`!).
  3. `pub fn resolve_transfer_week(...)` clearing bids deterministically (highest fee above seller reserve or release clause; tie-broken via `StreamDomain.TransferMarket`), transferring `Player` + `Contract` atomically between buyer and seller ledgers while preserving `18..=25` squad & `>= 2` GK invariants.
- **Verification Gate:** Property tests verifying conservation of players (no player cloned into two clubs simultaneously) and conservation of currency (`buyer_delta + seller_delta == 0` on inter-club transfers) across randomized transfer weeks.

### Task 3.4 — The 19 Deterministic Archetype Rival Policies
- **Role:** Domain (`caps: []`)
- **Depends On:** Task 2.4
- **Files:** `packages/sim/src/rivals.blood`, `packages/sim/src/rivals_tests.blood` (`namespace sim.rivals`)
- **Deliverables:**
  1. `@derive(Copy, Eq, Ord, Hash, Show) pub enum ClubArchetype { HighPressPossessor, PragmaticCounter, CompactLowBlock, WingOverloadDirect, YouthMoneyball }`.
  2. Pure decision generators for rival clubs:
     - `rival_match_plan(club: sim.domain.VerifiedClub, archetype: ClubArchetype, opponent_profile: sim.tactics.TacticalProfile) -> sim.tactics.VerifiedMatchPlan`,
     - `rival_weekly_directive(club: sim.domain.VerifiedClub, archetype: ClubArchetype, congested_week: bool_or_enum) -> sim.season.VerifiedWeeklyDirective` *(Note: use `ScheduleLoad` enum `.Normal` / `.Congested`, never a `bool` parameter!)*,
     - `rival_transfer_orders(...) -> Vec<sim.season.VerifiedTransferOrder>`.
- **Verification Gate:** Test running all 5 archetypes across random valid `VerifiedClub` rosters, proving every archetype produces 100% legal `VerifiedMatchPlan`s even under maximum injuries/suspensions (using graceful emergency squad selection when down to minimum fit players).

### Task 3.5 — Full `SeasonState` Stepper & League Tie-Breaker Engine
- **Role:** Domain (`caps: []`)
- **Depends On:** Tasks 3.1, 3.2, 3.3, 3.4
- **Files:** `packages/sim/src/season.blood`, `packages/sim/src/season_tests.blood` (`namespace sim.season`)
- **Deliverables:**
  1. `pub struct SeasonState` holding the 20 `VerifiedClub`s, `[ClubArchetype; 20]`, `[Fixture; 380]`, `[StandingRow; 20]`, head-to-head matrix, `TransferMarketPool`, current `SeasonPhase`, `SeasonSeed`, and `trial_index: u32`.
  2. Pure step transitions advancing `SummerWindow (1..=4)` -> `MatchWeek (1..=19)` -> `WinterWindow (1..=2)` -> `MatchWeek (20..=38)` -> `Completed`, invoking `sim.match_engine.simulate_fixture` on all 10 fixtures per round with keyed CRN streams.
  3. `pub fn rank_standings(rows: [StandingRow; 20], h2h: HeadToHeadTable) -> [StandingRow; 20]` sorting by Points desc, Goal Difference desc, Goals For desc, Head-to-Head points desc, `ClubId` asc.
- **Verification Gate:** End-to-end pure 38-round season test asserting: every club plays 38 matches, `sum(goals_for) == sum(goals_against)`, `sum(won) == sum(lost)`, `2 * sum(won) + sum(drawn) == 760`, and execution time of 1 full 380-match season in `--release` mode is `< 15 ms`.

---

## Phase 4: Datasets & 100-Season CRN Benchmark Harness (`packages/adapters`, `packages/bench`)

### Task 4.1 — Declarative 20-Club Scenario Tier Dataset & Loader
- **Role:** Adapter + Domain Parser
- **Depends On:** Task 3.5
- **Files:** `datasets/euro_premier_v1.json`, `packages/adapters/src/dataset.blood`, `packages/adapters/src/dataset_tests.blood`
- **Deliverables:**
  1. Author a realistic, copyright-clean 20-club × 22-player European top-flight dataset (`datasets/euro_premier_v1.json`) with distinct financial tiers, player profiles, and assigned `ClubArchetype`s, mapping the 3 benchmark targets (`TitleContender` = Club 1, `MidTablePush` = Club 9, `RelegationCrisis` = Club 18).
  2. Implement `bench.ports.DatasetSource` service and `adapters.dataset.FsDatasetLoader` layer decoding JSON via private wire DTOs into `VerifiedLeagueDataset` (with dataset content hash recorded for telemetry reproducibility).
- **Verification Gate:** Test loading `euro_premier_v1.json` under `std.sys.Host` and an in-memory `std.sys.MemFs` fixture, asserting all 20 clubs pass `sim.domain.parse_club` with zero rejections.

### Task 4.2 — Full-Season `ManagerAgent` Port & Single-Trial Orchestrator
- **Role:** Application Service (`caps: []`)
- **Depends On:** Task 4.1
- **Files:** `packages/bench/src/ports.blood`, `packages/bench/src/trial.blood`, `packages/bench/src/trial_tests.blood` (`namespace bench.campaign`)
- **Deliverables:**
  1. Expand `bench.ports.ManagerAgent` with cohesive turn operations:
     - `plan_transfer_week(ctx: TransferContext) -> Vec<sim.season.VerifiedTransferOrder> fails { AgentError }`
     - `plan_training_week(ctx: TrainingContext) -> sim.season.VerifiedWeeklyDirective fails { AgentError }`
     - `submit_match_plan(ctx: MatchContext) -> sim.tactics.VerifiedMatchPlan fails { AgentError }`
     - `revise_half_time(ctx: HalfTimeContext) -> Option<sim.match_engine.VerifiedHalfTimePlan> fails { AgentError }`
  2. Implement `run_full_season_trial(...) -> TrialWideEvent` advancing `SeasonState` from `SummerWindow` to `Completed`, applying fail-closed fallback penalties on `AgentError` and tallying causal attribution counters (`triggers_fired`, `schema_rejections`, `net_transfer_spend_eur`, `late_season_availability_bp`).
- **Verification Gate:** Deterministic full-season test with `BaselineHeuristicAgent` asserting identical `TrialWideEvent` outputs across repeated runs of `(seed: 20261230, trial: 0)`.

### Task 4.3 — Parallel 100-Season CRN Campaign Runner & Paired Bootstrap CI
- **Role:** Application Service (`caps: []`)
- **Depends On:** Task 4.2
- **Files:** `packages/bench/src/campaign.blood`, `packages/bench/src/stats.blood`, `packages/bench/src/campaign_tests.blood`
- **Deliverables:**
  1. Pure statistical aggregator `compute_campaign_report(trials: [TrialWideEvent], baseline_trials: Option<[TrialWideEvent]>, seed: u64) -> CampaignReport` calculating Mean, SD, `P10`/`P50`/`P90` points & xGD, Title/Top-4/Survival rates, and **10,000-resample deterministic paired bootstrap 95% CI** on `ΔPoints` and `ΔxGD`.
  2. Parallel 100-trial execution in `run_campaign` using Blood's structured concurrency (`std.tasks` bounded concurrency), collecting results in deterministic `trial_index` order `0..100`.
- **Verification Gate (Differential Equivalence Oracle):** Run a 20-trial campaign under `provide { std.tasks.Tasks.Deterministic }` vs multi-threaded `PoolTasks`, asserting bit-identical sporting outcomes and `CampaignReport` quantiles.

---

## Phase 5: LLM Wire Protocol, HTTP Client & Wide-Event Sinks (`packages/adapters`)

### Task 5.1 — Complete JSON Wire DTOs, Compact Prompt Renderer & 1-Shot Repair
- **Role:** Adapter
- **Depends On:** Task 4.2
- **Files:** `packages/adapters/src/wire.blood`, `packages/adapters/src/prompt.blood`, `packages/adapters/src/wire_tests.blood` (`namespace adapters.wire`)
- **Deliverables:**
  1. Extend `adapters.wire` private `@derive(std.Json)` structs to decode full 8-rule `TouchlineRuleWire` arrays, `HalfTimePlanWire`, `WeeklyDirectiveWire`, and `TransferOrdersWire`.
  2. Implement deterministic, token-compact Markdown/JSON state serializer (`render_match_prompt`, `render_weekly_prompt`, `render_transfer_prompt`) presenting exact squad IDs, stamina/morale/cards, opponent last-5-match zone vulnerabilities, and exact JSON schema contract in `< 1,800` input tokens.
  3. Implement `execute_with_single_repair` wrapper: on first `MalformedPayload` or `Invalid*Plan`, formats the typed domain error into a 1-shot repair prompt; if attempt #2 fails, fails closed and records `DecisionWideEvent` with `outcome: .RejectedAfterRepair`.
- **Verification Gate:** Behavior tests feeding deliberately broken LLM JSON (duplicate player ID, 6 substitutions, over-budget transfer bid, markdown code-fence wrapped JSON) into a fake 2-turn responder, verifying attempt #1 is rejected with an informative error, valid attempt #2 succeeds, and invalid attempt #2 fails closed.

### Task 5.2 — OpenAI / Anthropic / OpenRouter HTTP Adapter with `std.Redacted`
- **Role:** Adapter
- **Depends On:** Task 5.1
- **Files:** `packages/adapters/src/llm_http.blood`, `packages/adapters/src/llm_http_tests.blood` (`namespace adapters.llm`)
- **Deliverables:**
  1. Add `http`, `tls`, `crypto`, `ratelimit` packages via `blood pkg add` (updating `workspace.blood` `grants` as printed by `blood pkg add`).
  2. Define `LlmEndpointConfig` storing `api_key: std.Redacted<str>`, `base_url: str`, `model_id: str`, `timeout_ms: u64`, `max_requests_per_sec: u32`, `temperature_milli: u16 = 0`.
  3. Implement `pub layer HttpLlmAgent: bench.ports.ManagerAgent` enforcing per-call deadlines, GCRA rate limiting (`pkg/ratelimit`), strict JSON response extraction, `DecisionWideEvent` emission (latency, token counts, HTTP status), and zero secret leakage in error messages.
- **Verification Gate:** Hermetic loopback HTTP test (zero external internet calls) verifying request headers, JSON body serialization, rate-limit pacing, timeout translation to `AgentError.TransportTimeout`, and `std.Redacted` placeholder formatting on errors.

### Task 5.3 — Wide-Event JSONL & Leaderboard Artifact Writer
- **Role:** Adapter
- **Depends On:** Task 4.3
- **Files:** `packages/adapters/src/telemetry.blood`, `packages/adapters/src/telemetry_tests.blood` (`namespace adapters.telemetry`)
- **Deliverables:**
  1. `pub layer JsonlFileTelemetry: bench.ports.TelemetrySink` writing `trials.jsonl` and `decisions.jsonl` plus atomic `summary.json` (`std.sys.Fs.write_atomic`) containing full sporting quantiles, paired bootstrap CIs, and `p50`/`p95`/`p99` LLM latency & token totals.
- **Verification Gate:** `provide { std.sys.MemFs }` test asserting valid RFC 8259 JSONL output, atomic summary write, and exact `p50`/`p95`/`p99` latency quantile calculation.

---

## Phase 6: Terminal UI (`pkg/tui`) & Benchmark Calibration (`packages/adapters`, `packages/touchline`)

### Task 6.1 — Live 100-Season Benchmark Monitor TUI
- **Role:** Adapter (`pkg/tui`)
- **Depends On:** Task 4.3
- **Files:** `packages/adapters/src/tui_monitor.blood`, `packages/adapters/src/tui_monitor_tests.blood` (`namespace adapters.tui`)
- **Deliverables:**
  1. Add `tui` to `packages/adapters/package.blood`.
  2. Build retained-frame whole-cell integer dashboard showing: active `model_id` & `ScenarioTier`, completed trials (`k / 100`), ASCII/cell points distribution histogram, live `P10`/`P50`/`P90` vs baseline `ΔPoints`, schema compliance `%`, and `p50`/`p95`/`p99` LLM latency.
- **Verification Gate:** Hermetic `tui.TestApp` test running `tui.lint_layout` across `80x24` and `120x40` terminal dimensions with zero overflow/overlap issues.

### Task 6.2 — Interactive Human Manager TUI (`touchline play`)
- **Role:** Adapter (`pkg/tui`)
- **Depends On:** Task 3.5
- **Files:** `packages/adapters/src/tui_play.blood`, `packages/adapters/src/tui_play_tests.blood` (`namespace adapters.tui`)
- **Deliverables:**
  1. Interactive terminal game screens (`tui.kit.tabs`: *Squad & 4×5 Pitch*, *Touchline Rules*, *Opponent Scouting*, *Training & Morale*, *Transfer Market*, *League Table & Match Feed*).
  2. Human inputs compile through the **exact same** `parse_match_plan`, `parse_weekly_directive`, and `parse_transfer_orders` domain parsers as LLMs, displaying typed validation badges inline when a draft is incomplete.
- **Verification Gate:** `tui.TestApp` + `tui.audit_focus` + `tui.lint_layout` tests driving keyboard navigation through squad selection, rule creation, and match advance without a real PTY.

### Task 6.3 — Unified CLI Subcommands & Policy Separation Calibration Gate
- **Role:** Composition Root & End-to-End Verification
- **Depends On:** Tasks 5.2, 5.3, 6.1, 6.2
- **Files:** `packages/touchline/src/main.blood`, `packages/touchline/src/config.blood`, `packages/bench/src/calibration_tests.blood`
- **Deliverables:**
  1. Schema-validated `touchline.toml` configuration parser (rejecting unknown keys at startup) + CLI subcommands:
     - `touchline bench --config touchline.toml [--tier all|contender|midtable|relegation] [--trials 100] [--tui]`
     - `touchline play [--tier contender|midtable|relegation] [--seed N]`
     - `touchline calibrate [--trials 100] [--seed N]`
  2. Implement three zero-cost reference agent layers (`RandomLegalAgent`, `StaticMidBlockAgent`, `BaselineHeuristicAgent`) and run the **100-Season Causal Separation Calibration Gate** across all 3 `ScenarioTier`s:
     - Prove with 95% paired bootstrap confidence that `MeanPoints(BaselineHeuristicAgent) > MeanPoints(StaticMidBlockAgent) > MeanPoints(RandomLegalAgent)` by statistically significant margins (`lower_95_ci(ΔPoints) > +4.0` points/season), confirming that tactical adaptation, trigger rules, rotation, and squad management genuinely govern benchmark scores.
  3. Profile 100-season pure simulation throughput (`blood profile`) confirming `< 1.5s` total CPU time and flat RSS for 100 full 380-match baseline seasons.
