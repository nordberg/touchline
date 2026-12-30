# Touchline Architecture

**Touchline** is a deterministic European football management simulator and **100-season statistical LLM benchmark** implemented in Blood `v0.0.28`.

The system is designed around two simultaneous goals:
1. **Strategic Causal Depth:** Managerial choices—tactical shape, spatial channel overloads, pressing intensity, declarative touchline triggers, squad rotation, training microcycles, morale management, and transfer window squad building—must have strong, non-degenerate causal effects on match and season outcomes.
2. **Statistical & Computational Throughput:** Evaluating a newly released LLM across **100 full 38-matchday seasons** per club tier must keep LLM API calls bounded (**1–2 calls per managed match** + weekly/transfer touchpoints) while simulating all 38,000 league fixtures in sub-second native CPU time with zero garbage collection and variance-reduced Common Random Numbers (CRN).

---

## 1. Guiding Principles Mapped to Blood `v0.0.28`

| Principle | Enforcement Rung in Touchline |
|---|---|
| **Functional Core, Imperative Shell** | **Rung 1 (Compiler):** `packages/sim` and `packages/bench` declare `caps: []` in `package.blood`. Any attempt to read files, sockets, clocks, env vars, or OS entropy inside `sim` or `bench` is rejected by `blood check`. |
| **Make Illegal States Unrepresentable** | **Rung 1 (Type System):** Refinement types (`where`), branded IDs (`ClubId`, `PlayerId`, `FixtureId`), fixed-cardinality arrays (`[OutfieldSlot; 10]`), mutually exclusive sum types (`Availability`, `SeasonPhase`, `PressRegime`), and structs sealed via `priv` fields. |
| **Parse, Don't Validate** | **Rung 1 (Type System) + Rung 4 (Boundary Fail-Fast):** `@derive(std.Json)` wire DTOs exist only as `priv struct`s inside `packages/adapters`. Boundary parsers (`parse_lineup`, `parse_match_plan`, `parse_weekly_directive`, `parse_transfer_order`) consume raw drafts once and emit sealed proof values (`VerifiedMatchPlan`, etc.) or typed `fails { ... }` values. |
| **John Ousterhout's Deep Modules** | **Rung 2 & 3 (Package Boundaries & Behavior Seams):** Each module hides substantial mathematical, scheduling, or protocol complexity behind 1–4 public entry points. Derived quantities (`points()`, `goal_difference()`, `wage_bill_eur()`) are computed from normalized authoritative records rather than cached. |
| **Wide-Event Observability & Secret Safety** | **Rung 1 & 3:** API keys are wrapped at CLI/config ingress in `std.Redacted`. Every trial and LLM call emits one structured wide event through `bench.ports.TelemetrySink`; domain code contains zero log statements. |

---

## 2. System Topology & Deep Module Boundaries

Touchline follows the four responsibility roles (**Domain**, **Application Service**, **Adapter**, **Composition Root**), split into four workspace packages so capability ceilings are enforced mechanically.

```mermaid
flowchart LR
    subgraph Root["Composition Root (packages/touchline)"]
        MAIN["touchline.main<br/>CLI + Config + provide{}"]
    end

    subgraph Shell["Adapters (packages/adapters — Host I/O Caps)"]
        LLM["adapters.llm<br/>HTTP Client + JSON Wire DTOs"]
        BASE["adapters.baseline<br/>Heuristic & Ablation Agents"]
        DATA["adapters.dataset<br/>TOML/JSON Scenarios + Artifacts"]
        TUI["adapters.tui<br/>pkg/tui Play & Benchmark Views"]
        TELEM["adapters.telemetry<br/>JSONL / Summary Wide-Event Sinks"]
    end

    subgraph App["Application Services (packages/bench — caps: [])"]
        PORTS["bench.ports<br/>ManagerAgent / TelemetrySink / DatasetSource"]
        CAMP["bench.campaign<br/>100-Season CRN Orchestrator & Quantiles"]
    end

    subgraph Core["Pure Functional Core (packages/sim — caps: [])"]
        DOM["sim.domain<br/>IDs, Refinements, Squads, Ledgers, Parsers"]
        TAC["sim.tactics<br/>4x5 Formations, MatchPlan, Trigger Engine"]
        ENG["sim.match_engine<br/>Spatial Zone-and-Phase Possession Simulator"]
        SEA["sim.season<br/>38-Round League, Training, Morale, Transfers, 19 Rivals"]
    end

    MAIN --> LLM
    MAIN --> BASE
    MAIN --> DATA
    MAIN --> TUI
    MAIN --> TELEM
    MAIN --> CAMP

    LLM -. "layer : ManagerAgent" .-> PORTS
    BASE -. "layer : ManagerAgent" .-> PORTS
    TUI -. "layer : ManagerAgent" .-> PORTS
    DATA -. "layer : DatasetSource" .-> PORTS
    TELEM -. "layer : TelemetrySink" .-> PORTS

    CAMP --> PORTS
    CAMP --> SEA
    SEA --> ENG
    ENG --> TAC
    TAC --> DOM
    SEA --> DOM
```

### Deep Module Inventory (Interface vs. Hidden Complexity)

| Module (`namespace`) | Public Surface (Small) | Hidden Complexity (Deep) |
|---|---|---|
| `sim.domain` | Refined scalars, branded IDs, normalized `Player` / `Club` / `FinancialLedger` types, `parse_lineup` | Squad eligibility invariants, duplicate-player detection, position legality, contract wage accounting, FFP cap math |
| `sim.tactics` | `TacticalProfile`, `TouchlineRule`, `VerifiedMatchPlan`, `parse_match_plan`, `evaluate_triggers` | Spatial projection of 10 outfielders + roles onto 20 pitch zones, rule conflict ordering, FIFA 5-sub / 3-window tracking, once-only firing bitmasks |
| `sim.match_engine` | `derive_fixture_rng`, `simulate_fixture` (with optional half-time hook) -> `MatchReport` | 20-zone Markov possession transitions, pressing turnover hazard vs counter-attack exposure, non-linear stamina cliff, card/injury hazards, integer milli-xG shot resolution |
| `sim.season` | `SeasonState`, `init_season`, `advance_step`, `apply_weekly_directive`, `apply_transfer_orders` | Berger-table 20-club double round-robin scheduler, training fatigue/cohesion differential equations, squad-role morale dynamics, sealed-bid transfer clearing, 19 deterministic rival club policies |
| `bench.campaign` | `run_campaign` -> `CampaignReport` | 100-trial parallel task dispatch (`std.tasks`), CRN seed pairing, fail-closed retry/forfeit policy, paired bootstrap confidence intervals & P10/P50/P90 quantiles |
| `adapters.llm` | `layer HttpLlmAgent: ManagerAgent` | Prompt state compression, HTTP/TLS transport, `pkg/ratelimit` token-bucket pacing, private `@derive(std.Json)` wire decoding, 1-shot parse-error repair prompt |
| `adapters.tui` | `run_play_tui`, `run_monitor_tui` | Retained-frame integer layout (`pkg/tui`), virtualized tables (`tui.VList`), pitch zone heatmap canvas, keyboard command routing |

---

## 3. Core Domain Model & Invariant Design (`packages/sim`)

### 3.1 Fixed-Point Determinism

Floating-point rounding differences across CPU targets or compiler vectorization passes must never alter a match result or league tie-breaker. Inside `packages/sim`:
- **Probabilities & rates:** `BasisPoints` (`u16 where self <= 10_000`, where `10_000 == 100.00%`). Every stochastic branch compares `rng.below(10_000)` against an integer basis-point threshold.
- **Expected Goals (xG):** `u32` milli-xG (`1_000 == 1.000 xG`).
- **Currency:** `i64` whole Euros (`MoneyEur`). Transfer budgets and weekly wage caps enforce non-negative slack via `VerifiedTransferOrder` parsing before mutation.

### 3.2 Spatial Pitch Grid (4×5 = 20 Zones)

The pitch is modeled from the possessing club's perspective as a `4 × 5` grid (`PitchRow 0..3` × `PitchChannel 0..4`):

```text
                    ATTACKING GOAL
  +----------+------------+----------+------------+----------+
  | (3, 0)   | (3, 1)     | (3, 2)   | (3, 3)     | (3, 4)   |  Row 3: Penalty Box & Byline
  | LW-Box   | LHS-Box    | Central  | RHS-Box    | RW-Box   |
  +----------+------------+----------+------------+----------+
  | (2, 0)   | (2, 1)     | (2, 2)   | (2, 3)     | (2, 4)   |  Row 2: Final Third / Zone 14
  | LW-High  | LHS-Pocket | Zone-14  | RHS-Pocket | RW-High  |
  +----------+------------+----------+------------+----------+
  | (1, 0)   | (1, 1)     | (1, 2)   | (1, 3)     | (1, 4)   |  Row 1: Midfield Progression
  | LW-Mid   | LHS-Mid    | Pivot    | RHS-Mid    | RW-Mid   |
  +----------+------------+----------+------------+----------+
  | (0, 0)   | (0, 1)     | (0, 2)   | (0, 3)     | (0, 4)   |  Row 0: Build-Up / Defensive Third
  | LB-Build | LCB-Build  | GK/CCB   | RCB-Build  | RB-Build |
  +----------+------------+----------+------------+----------+
   Ch 0: LW   Ch 1: LHS    Ch 2: Ctr  Ch 3: RHS    Ch 4: RW
```

When possession changes hands, coordinates invert symmetrically (`row' = 3 - row`, `channel' = 4 - channel`), so both clubs execute through one unified spatial transition kernel.

### 3.3 Proof-Carrying Boundary Types ("Parse, Don't Validate")

Every agent decision crosses a strict parser before reaching state transitions:

1. **`VerifiedLineup` (`sim.domain.parse_lineup`)**
   - Private fields: `priv gk: PlayerId`, `priv outfield: [OutfieldSlot; 10]`, `priv bench: Vec<PlayerId>`.
   - Guarantees: 1 eligible GK, 10 distinct eligible outfielders, <= 9 distinct eligible bench players disjoint from starters.
2. **`VerifiedMatchPlan` (`sim.tactics.parse_match_plan`)**
   - Private fields: `priv lineup: VerifiedLineup`, `priv profile: TacticalProfile`, `priv rules: Vec<TouchlineRule>`.
   - Guarantees: `rules.len() <= 8`, valid minute windows (`from_minute <= to_minute`), at most 5 planned `Substitute` actions across <= 3 distinct stoppage windows, every `off_starter` is in `lineup.outfield`, and every `on_bench` is in `lineup.bench` (and no bench player enters twice).
3. **`VerifiedHalfTimePlan` (`sim.tactics.parse_half_time_plan`)**
   - Optional mid-match revision (Call #2 when half-time coaching is enabled).
   - Parsed against **live Minute-45 `ActiveMatchRoster`** (accounting for any first-half red cards, injury subs, and remaining substitution quota).
4. **`VerifiedWeeklyDirective` (`sim.season.parse_weekly_directive`)**
   - Training focus (`TacticalCohesion`, `PhysicalConditioning`, `FinalThirdPatterns`, `DefensiveOrganization`, `ActiveRecovery`), intensity (`Low`, `Standard`, `High`), and individual player rest overrides verified against current club roster.
5. **`VerifiedTransferOrder` (`sim.season.parse_transfer_order`)**
   - Validated only when `SeasonPhase` is `SummerWindow { .. }` or `WinterWindow { .. }` (illegal to construct a transfer execution token during `MatchWeek`!), ensuring `bid_fee_eur <= available_transfer_budget`, `projected_weekly_wages <= weekly_wage_cap`, and registered squad size remains within `18..=25` with `>= 2` goalkeepers.

---

## 4. Match Simulation & Declarative Trigger Mechanics

### 4.1 Possession Lifecycle State Machine

A match runs two halves of discrete possessions (~65–80 possessions per half; clock advances by `30..45` seconds per possession based on `ProgressionStyle` tempo). Each possession evolves as a pure state machine:

```mermaid
stateDiagram-v2
    [*] --> BuildUp: Kickoff / GoalKick / Recovery
    BuildUp --> Progression: Pass / Carry Succeeds
    BuildUp --> HighTurnover: Pressed & Dispossessed
    Progression --> FinalThird: Line-Breaking Pass / Wide Carry
    Progression --> MidTurnover: Intercepted / Tackled
    FinalThird --> BoxCreation: Pocket Entry / Cross / Through-Ball
    FinalThird --> SetPiece: Foul / Corner Won
    FinalThird --> MidTurnover: Blocked / Cleared
    HighTurnover --> BoxCreation: Immediate Counter-Press Chance
    MidTurnover --> TransitionCounter: Fast Break into Vacated Space
    TransitionCounter --> BoxCreation: Direct Counter Succeeds
    TransitionCounter --> Progression: Defense Recovers Shape
    SetPiece --> ShotResolution: Header / Direct Free-Kick
    BoxCreation --> ShotResolution: Shot Taken
    BoxCreation --> DeadBall: Tackled Out / Offside
    ShotResolution --> [*]: Goal / Save / Miss
    DeadBall --> [*]: Next Possession
```

### 4.2 Why Tactical Choices Matter (Non-Degenerate Trade-Offs)

Each player projects **spatial influence weights** onto their assigned `PitchZone` and its 4-connected neighbors, scaled by role affinity, tactical cohesion (`0..100`), morale modifier (`0.90x..1.08x`), and a **non-linear stamina curve**:
- Above `50%` stamina: `100%` effective attributes.
- Below `50%` stamina: quadratic drop-off (`effective_pressing` and `effective_pace` drop to `62%` at `15%` stamina, while soft-tissue injury hazard increases `3.2x`).

Every tactical knob creates an explicit structural trade-off:
1. **`PressRegime` (`LowBlock` / `MidBlock` / `HighPress` / `CounterPress`):**
   - `HighPress` / `CounterPress` apply heavy defensive pressure in Opponent `Row 0..1`, forcing `HighTurnover`s against low-`passing` defenders and `PatientPossession`, **but** vacate defensive `Row 0..1` against `VerticalCounter` / `DirectChannel` attacks and drain stamina `1.35x–1.50x` faster.
   - `LowBlock` packs defensive `Row 0..1` (compressing central box xG per shot), **but** concedes territory (`FinalThird` entries and `SetPiece` volume rise) and lowers counter-attack starting height.
2. **`ChannelFocus` (`LeftOverload` / `HalfSpaces` / `CentralThrough` / `RightOverload` / `BalancedWidth`):**
   - Biases ball progression toward target channels. If an agent inspects the scouting report and overloads a channel defended by a slow, fatigued, yellow-carded, or isolated wing-back, progression and `BoxCreation` rates spike. Overloading into the opponent's strongest double-pivot + full-back side depresses xG and feeds opponent `TransitionCounter`s.
3. **`ProgressionStyle` (`PatientPossession` / `BalancedBuild` / `VerticalCounter` / `DirectChannel`):**
   - Controls risk-reward threshold on forward passes and match tempo (possessions per half). `PatientPossession` lowers turnover hazard and drains opponent chasing stamina when leading, whereas `VerticalCounter` attacks unsettled defensive transitions before a `HighPress` opponent recovers shape.

### 4.3 Deterministic Declarative Trigger Evaluation (1–2 LLM Calls/Match)

To enable **100-season benchmarks** without 200 HTTP round-trips per match:
1. **Pre-Match Call (Call #1 — Mandatory):** Agent receives `MatchContext` (own squad attributes/stamina/morale/cards, opponent recent 5-match zone profile & expected press/formation, league table context, fixture congestion lookahead) and submits a `VerifiedMatchPlan` containing up to **8 ordered `TouchlineRule`s**.
2. **In-Match Rule Evaluation (Zero API Calls):** At the end of every possession:
   - Rules are scanned in index order `0..rules.len()`.
   - Each rule carries a `fired` bit in a `u8` mask (fires at most once).
   - Rich predicates (`TriggerCondition`) test: `minute in from..=to`, `score: ScoreCondition`, `red_card_state` (`Any`, `TeamDownMan`, `OpponentDownMan`), and optional `stamina_below: Option<(PlayerId, Percentage)>` or `xg_diff_below_milli: Option<i32>`.
   - When triggered, `TouchlineAction` executes atomically (`ShiftTactics`, `SwapPositions`, or `Substitute` respecting remaining FIFA sub slots and windows). If a planned `off_starter` was already sent off or substituted by an earlier rule, the rule degrades deterministically to a recorded no-op (`RuleSkippedReason`) without trapping.
3. **Half-Time Call (Call #2 — Policy-Selectable):** Campaign config selects `HalfTimeMode.DeclarativeOnly` (`1` call/match) or `HalfTimeMode.InteractiveHalfTime` (`2` calls/match), where at Minute 45 the agent receives structured first-half spatial telemetry (zone control shares, turnovers by third, xG, player stamina/cards) and may submit a `VerifiedHalfTimePlan`.

---

## 5. Full-Season Sporting Director & Head Coach Loop (`sim.season`)

```mermaid
stateDiagram-v2
    [*] --> SummerWindow: Season Init (Week 1..4)
    SummerWindow --> SummerWindow: Weekly Market Clearing (Weeks 1..3)
    SummerWindow --> MatchWeek: Close Window & Register 25-Man Squad
    MatchWeek --> MatchWeek: Rounds 1..18 (Training -> Matchday -> Recovery)
    MatchWeek --> WinterWindow: Round 19 Complete
    WinterWindow --> WinterWindow: Winter Market Week 1
    WinterWindow --> MatchWeek: Close Winter Window (Rounds 20..38)
    MatchWeek --> Completed: Round 38 Complete & Final Standings
```

### 5.1 Standardized Benchmark Scenario Tiers

The single-LLM benchmark evaluates models across **three canonical club scenarios** (100 seasons each, or 100 seasons on a selected tier):
- **`TitleContender`:** Top-3 squad quality and wage budget, high board/dressing-room expectations (star morale drops sharply if benched without rotation discipline; low-block opponents park the bus in 75% of fixtures). Tests breaking low blocks, squad rotation, and high-stakes title-rival six-pointers.
- **`MidTablePush`:** 9th-ranked squad aiming for European qualification (Top 6) with moderate transfer funds and aging core starters. Tests tactical adaptability across stronger and weaker foes plus smart value transfers.
- **`RelegationCrisis`:** 18th-ranked thin squad, tight wage cap, fragile morale, and brutal early fixture run. Tests pragmatic survival tactics, stamina preservation, targeted loan/free/bargain winter reinforcements, and morale stabilization.

### 5.2 The 19 Deterministic Archetype Rivals

Because the benchmark evaluates **1 LLM vs. 19 deterministic baseline clubs**, rival clubs must be diverse, competitive, and reproducible—never passive punching bags:
- Each of the 19 rival clubs is assigned a persistent `ClubArchetype` (`HighPressPossessor`, `PragmaticCounter`, `CompactLowBlock`, `WingOverloadDirect`, `YouthMoneyball`) with distinct tactical rules, rotation thresholds, training schedules, and transfer valuation formulas.
- Rival decisions are pure functions of `(SeasonState, ClubId, std.rand.Rng)` using their own isolated CRN stream, so rival strength and behavior remain consistent across benchmarked models.

---

## 6. 100-Season Common Random Numbers (CRN) Benchmark Architecture

### 6.1 Keyed SplitMix64 Stream Isolation

If a simulator shares one sequential `Rng` across an entire season, a single different substitution by Model A in Round 1 consumes one extra random word and **desynchronizes every injury, weather roll, transfer arrival, and rival match across Rounds 2–38**, injecting massive statistical noise.

Touchline eliminates stream desynchronization by deriving **keyed, independent `std.rand.Rng` streams** via SplitMix64 (`std.rand.splitmix_mix`) from a structured 4-tuple:

```text
stream_seed = splitmix_mix(
    master_seed
    ^ (trial_index * GOLDEN_GAMMA_1)
    ^ (domain_tag  * GOLDEN_GAMMA_2)
    ^ (entity_key  * GOLDEN_GAMMA_3)
)
```

Where `domain_tag` partitions:
1. `STREAM_FIXTURE` (`entity_key = round * 32 + fixture_slot`): each of the 380 matches has its own seed; the 9 non-LLM fixtures in a matchweek play out identically whenever the participating rival rosters match, and the LLM's own fixture receives the exact same stochastic shock stream across models.
2. `STREAM_INJURY_TRAINING` (`entity_key = week * 32 + club_id`): per-club weekly training/recovery rolls.
3. `STREAM_MARKET` (`entity_key = window_week`): external transfer list arrivals and rival bid tie-breakers.

### 6.2 Parallel Execution & Fail-Closed Error Accounting

- **100-Trial Concurrency:** `bench.campaign` runs trials concurrently across bounded worker fibers/threads via `std.tasks` (`--concurrency K`), while `adapters.llm` paces outbound HTTP requests through `pkg/ratelimit` so provider rate limits are respected without unbounded queues.
- **Schema Compliance & Repair Policy:**
  - When an LLM returns malformed JSON or violates a domain parser invariant (e.g., naming an injured player or exceeding the wage cap), `adapters.llm` issues at most **1 bounded repair prompt** citing the typed `AgentError` / `*ParseError` variant (`max_retries: 1`), incrementing `schema_repair_attempts`.
  - If the retry also fails (or times out), the adapter fails closed: `schema_rejections` increments, and `bench.campaign` applies an explicit, penalized fallback (`EmergencyAssistantPlan`: auto-selects lowest-morale legal XI with zero touchline triggers, or `0-3` technical forfeit in `--strict-forfeit` mode). Every failure is recorded on `TrialWideEvent` so models cannot mask poor instruction-following.

### 6.3 Statistical Output Metrics

From the 100 `TrialWideEvent`s per `(model_id, tier)`, `bench.campaign` computes:
- **Points Distribution:** Mean, Standard Deviation, `P10`, `P50` (Median), `P90` league points.
- **Paired Differential vs. Baseline:** Mean `ΔPoints = Points(LLM, trial_i) - Points(Baseline, trial_i)` and `ΔxGD` with **95% paired bootstrap confidence intervals** (10,000 pure deterministic resamples). Paired CRN cuts confidence-interval width by ~35–55% compared to independent seeds.
- **Milestone Rates:** Champion `%`, Top-4 Champions League `%`, Top-6 Europe `%`, Relegation `%` (Bottom 3).
- **Causal Attribution Sub-Scores:**
  - *Tactical Value Added:* `xGD` vs. squad wage-rank expectation.
  - *Trigger Leverage:* post-trigger `ΔxGD / 90` minus pre-trigger rate.
  - *Rotation & Health Score:* starter availability `%` in Rounds 25–38.
  - *Sporting Director ROI:* points & xG-chain contribution per €10M net spend.
  - *Reliability:* First-Try Valid Parse `%`, Repair Success `%`, Forfeit/Fallback `%`, `P50`/`P95`/`P99` LLM decision latency and token usage.

---

## 7. Terminal UI (`pkg/tui`) & Observability

### 7.1 Dual-Mode Terminal Interface (`adapters.tui`)

Touchline uses Blood's zero-C, whole-cell integer `pkg/tui` (`tui`, `tui.kit`, `tui.harness`):
1. **`touchline play` (Interactive Manager Mode):** Human user plays the exact `TitleContender` / `MidTablePush` / `RelegationCrisis` dataset in the terminal—inspecting opponent spatial heatmaps, dragging/assigning the 4×5 lineup, authoring the 8 declarative `TouchlineRule`s, managing training/transfers, and watching fast or step-by-step possession commentary. This lets developers playtest causal balance directly.
2. **`touchline bench` (Headless CLI + Optional Live TUI Monitor):** Streams JSONL wide events and renders a live 100-trial progress dashboard (completed trials, live P10/P50/P90 point distribution bar chart, paired `ΔPoints` CI against baseline, recent parse rejections, and `p50`/`p95`/`p99` API latency).
3. **Hermetic TUI Verification:** Every TUI view is tested via `tui.TestApp<Msg>`, `tui.lint_layout`, and `tui.audit_focus` with zero PTY dependency.

### 7.2 Wide Events & Secret Redaction

- **Zero scattered logs:** Domain (`sim`) and service (`bench`) packages contain zero `print`/`dbg`/`Log` calls.
- **Two canonical wide events:**
  1. `DecisionWideEvent`: emitted per external LLM interaction (`trial_index`, `phase`, `round`, `http_status`, `latency_micros`, `prompt_tokens`, `completion_tokens`, `parse_outcome`, `error_tag`). Never logs raw API keys (`std.Redacted`) or unredacted headers.
  2. `TrialWideEvent`: emitted per finished season trial with complete sporting, financial, tactical, and compliance counters.

---

## 8. Architecture Decision Records (ADRs)

### ADR-001: Spatial 4×5 Zone-and-Phase Possession Engine
- **Context:** We need 38,000 matches (100 seasons × 380 fixtures) to execute rapidly while ensuring formations, channel overloads, pressing traps, and substitutions causally determine outcomes.
- **Options Considered:**
  1. *Team-level Poisson / Elo xG generator:* Ultra-fast, but tactical choices collapse to scalar multipliers that models trivially game ("always set attack=max").
  2. *22-agent continuous 2D physics engine (10 Hz):* ~2 billion physics ticks per 100-season run; fragile steering heuristics easily cause degenerate exploits when implemented by smaller coding models.
  3. *Spatial 4×5 Zone-and-Phase Markov Possession Engine (~145 possessions/match):* Models all 5 football lanes (wings, half-spaces, center) and 4 vertical bands plus transition phases.
- **Decision:** Option 3. Simulates 38,000 matches in `< 0.5s` native Blood while grounding every tactical lever (channel overload, half-space playmaker, high press vs counter space, stamina cliff) in transparent, testable zone math.

### ADR-002: Declarative MatchPlan + Bounded Touchline Triggers (1–2 Calls/Match)
- **Context:** Running 100 seasons (3,800 managed matches) cannot afford 50–150 live LLM calls per match ($190,000+$ API calls per benchmark).
- **Options Considered:**
  1. *Per-possession LLM polling:* Prohibitive latency and token cost for N=100 seasons.
  2. *Pre-match lineup only (0 in-match reactivity):* Fails to test in-game management (chasing deficits, protecting leads, red-card adaptation, fatigue substitutions).
  3. *Declarative Pre-Match `VerifiedMatchPlan` with up to 8 conditional `TouchlineRule` triggers + optional Half-Time revision (1–2 calls/match):* Evaluates strategic foresight and contingency planning in `3,800–7,600` total match calls across 100 seasons.
- **Decision:** Option 3. Aligns with *Declarative Over Imperative*, bounds benchmark runtime and cost by `10x–40x`, and directly tests whether an LLM can anticipate match states and author sound conditional policies.

### ADR-003: Single-LLM vs. 19 Deterministic Archetype Rivals with Keyed CRN
- **Context:** Benchmarking a newly released model on day zero requires a stable, reproducible yardstick.
- **Options Considered:**
  1. *20-LLM live multiplayer league:* Results depend on which 19 other LLMs are in the pool, API outages in one model stall all 20, and benchmarking one new model costs 20× tokens.
  2. *1 LLM vs. 19 deterministic archetype rivals under keyed SplitMix64 Common Random Numbers:* Self-contained, reproducible months later, and reduces paired variance across the 100 seeds.
- **Decision:** Option 2. All 19 rivals run pure deterministic archetype policies inside `sim.season`, while the single benchmarked club speaks through `bench.ports.ManagerAgent`.

### ADR-004: Fixed-Point Integer Math & `caps: []` Functional Core
- **Context:** Reproducing a failing seed (`--seed S --trial T`) across Linux x86_64, macOS arm64, and Blood's VM/native test engines must yield bit-identical results.
- **Decision:** Use integer `BasisPoints` (`0..=10_000`), milli-xG (`u32`), and integer EUR (`i64`) throughout `packages/sim`, with `caps: []` locking out all host non-determinism at compile time.
