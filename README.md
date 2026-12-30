# Touchline

**Touchline** is a high-performance European football management simulator and **100-season statistical LLM benchmark** written in [Blood (`v0.0.28`)](https://blood-lang.org/).

It evaluates newly released LLMs as full-season **Head Coach + Sporting Director** decision-makers (tactics, starting XIs, declarative in-match touchline triggers, training/fatigue, dressing-room morale, and transfer windows) against 19 deterministic archetype rival clubs across **100 paired Common Random Numbers (CRN) seasons** per standardized club tier.

---

## Documentation Map

- **[`AGENTS.md`](AGENTS.md)** — Mandatory Blood `v0.0.28` syntax/ownership guardrails, architectural laws, and verification gates for implementing agents.
- **[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)** — Deep-module architecture, spatial 4×5 zone-and-phase match engine, declarative `MatchPlan` + trigger semantics, season/transfer state machine, 100-season CRN benchmark design, `pkg/tui` terminal architecture, wide-event observability, and ADRs.
- **[`docs/ROADMAP.md`](docs/ROADMAP.md)** — Dependency-ordered, atomic implementation tasks tailored for less complex models, complete with file targets, signatures, invariants, and verification gates.

---

## Workspace Structure

```mermaid
flowchart TD
    CLI["packages/touchline<br/>Composition Root (CLI & Config)"]
    ADAPT["packages/adapters<br/>Imperative Shell (LLM HTTP, Datasets, TUI, JSONL)"]
    BENCH["packages/bench (caps: [])<br/>Application Services & Narrow Ports (100x CRN Runner)"]
    SIM["packages/sim (caps: [])<br/>Pure Functional Core (Domain, Tactics, Spatial Match, Season)"]

    CLI --> ADAPT
    CLI --> BENCH
    CLI --> SIM
    ADAPT --> BENCH
    ADAPT --> SIM
    BENCH --> SIM
```

| Package | Role | Host `caps` | Responsibility |
|---|---|---|---|
| `packages/sim` | Domain (Functional Core) | `[]` (Zero) | Branded IDs, refinement types, `priv`-sealed proof types, boundary parsers, 20-zone Markov possession match engine, declarative touchline trigger evaluator, 38-round European season + transfer/morale/training engine |
| `packages/bench` | Application Service | `[]` (Zero) | Consumer-declared narrow `service` ports (`ManagerAgent`, `TelemetrySink`, `DatasetSource`), 100-season paired-seed CRN campaign runner, bootstrap/quantile statistics |
| `packages/adapters` | Boundary Adapters | `Clock, Fs, Net, Env, Stdio, Random, Scheduler` | Private `@derive(std.Json)` wire DTOs, OpenAI/Anthropic-compatible HTTP client, deterministic rival/baseline layers, TOML/JSON dataset loader, `pkg/tui` terminal dashboards, wide-event sinks |
| `packages/touchline` | Composition Root | `Clock, Fs, Net, Env, Stdio, Tty, Random, Scheduler` | `@derive(cli.Command)` CLI, `std.Redacted` secret wrapping, `provide { ... }` layer wiring, process exit codes |

---

## Quickstart

```bash
export PATH="$HOME/.blood/bin:$PATH"

# Typecheck, ownership-check, and capability-check all workspace packages
blood check --all-errors

# Run unit, service-seam, and std.Tape property tests
blood test --all-reaching

# Enforce zero lint warnings/advice (no silent catches, unmarked Copy, or dead exports)
blood lint

# Build and run the native binary
mkdir -p bin
blood build touchline.main -o ./bin/touchline
./bin/touchline --trials 100 --seed 20261230
```

---

## Ubiquitous Language Glossary

All code, telemetry attributes, prompts, and docs use these exact domain terms:

- **Campaign:** A complete benchmark evaluation of one `model_id` on one `ScenarioTier` across `N` (default `100`) paired `Trial`s derived from a `SeasonSeed`.
- **Trial:** One complete simulated 38-matchday European league season (including summer and winter transfer windows) indexed by `trial_index in 0..N`.
- **Common Random Numbers (CRN):** Variance-reduction protocol where every `(SeasonSeed, trial_index, stream_tag)` derives an isolated deterministic `std.rand.Rng` stream via SplitMix64 so two LLMs experience identical external random draws (fixture weather, rival seeds, injury rolls, market arrivals) at matching decision points.
- **Scenario Tier:** One of three standardized starting club conditions (`TitleContender`, `MidTablePush`, `RelegationCrisis`) testing distinct strategic trade-offs.
- **Pitch Zone:** One cell `(PitchRow 0..3, PitchChannel 0..4)` of the 20-zone spatial grid (4 longitudinal bands × 5 lateral channels: Left Wing, Left Half-Space, Center, Right Half-Space, Right Wing).
- **Possession:** A discrete passage of play (~130–160 per match) transitioning through spatial pitch zones and phases (`BuildUp`, `Progression`, `FinalThird`, `BoxCreation`, `TransitionCounter`, `SetPiece`) until a turnover, shot, foul, or stoppage.
- **Verified Match Plan (`VerifiedMatchPlan`):** Proof-carrying pre-match directive produced once per match (with an optional Half-Time revision) containing a `VerifiedLineup`, an initial `TacticalProfile`, and up to 8 ordered declarative `TouchlineRule`s.
- **Touchline Rule (`TouchlineRule`):** A declarative `(TriggerCondition, TouchlineAction)` pair evaluated deterministically inside `sim.match_engine` at possession boundaries (e.g., tactical shift or substitution when trailing after minute 65 or when starter stamina drops below threshold).
- **Weekly Directive (`VerifiedWeeklyDirective`):** Proof-carrying between-match decision setting microcycle training focus/intensity, player rest overrides, and dressing-room interaction.
- **Transfer Order (`VerifiedTransferOrder`):** Proof-carrying market bid, sale listing, or contract renewal checked against club cash, wage cap, and squad registration limits during `SummerWindow` or `WinterWindow`.
- **Trial Wide Event (`TrialWideEvent`):** Canonical structured telemetry record emitted once per completed season trial (and once per match/LLM call at child span granularity), from which all leaderboard quantiles and diagnostic metrics are derived.
