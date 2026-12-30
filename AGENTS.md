# AGENTS.md — Touchline Implementation Handbook

Read this file completely before modifying or adding any `.blood` file in this repository.
This project targets **Blood `v0.0.28`** (`workspace.blood` pins `toolchain: "0.0.28"`). Because most LLMs have zero pre-training exposure to Blood, **never guess Rust, Go, Swift, or Zig syntax**. Follow the verified rules below and inspect existing definitions with `blood show` and `blood map`.

---

## 1. Non-Negotiable Architectural Principles

Every diff must satisfy all four core principles as mechanical proof obligations:

1. **John Ousterhout's Deep Modules & Engineering Philosophy**
   - **Deep modules over shallow wrappers:** A module earns its existence by hiding significant domain rules, spatial math, scheduling, or wire translation behind a small, stable interface. Never create `utils.blood`, `helpers.blood`, `common.blood`, pass-through wrappers, or option bags mirroring every caller.
   - **Single source of truth:** Store authoritative facts once (`won`, `drawn`, `lost`, `goals_for`, `goals_against`, individual `Contract.weekly_wage_eur`) and compute derived views (`points()`, `goal_difference()`, `total_wage_bill()`) via pure companion methods. Never store cached derived fields that can drift.
   - **Converge before adding:** Merge overlapping concepts into one stricter abstraction rather than adding flags or special-case branches.
   - **Readable over clever:** Clear data tables, exhaustive `match` expressions, and plain arithmetic beat clever macro/type gymnastics.

2. **Parse, Don't Validate**
   - All external inputs—LLM JSON responses, TOML/JSON league datasets, CLI flags, TUI commands—are untrusted boundary data.
   - Wire DTOs (`@derive(std.Json)` structs) live **strictly inside `packages/adapters`** as `priv struct`s. Never export wire DTOs or pass raw strings/unbounded integers into `bench` or `sim`.
   - Parse boundary data **once** into refined domain types (`where` refinement types like `Rating`, `PitchRow`, `MatchMinute`, and proof-carrying structs sealed with `priv` fields like `VerifiedLineup`, `VerifiedMatchPlan`, `VerifiedWeeklyDirective`, `VerifiedTransferOrder`).
   - Downstream core functions accept proof-carrying types (`VerifiedMatchPlan`), never raw drafts (`RawMatchPlanDraft`), and never re-check invariants already proven by the parser.

3. **Make Illegal States Unrepresentable**
   - **No boolean state machines or boolean parameters:** Never write `is_injured: bool, is_suspended: bool` or `fn simulate(..., high_press: bool)`. Use mutually exclusive sum types (`Availability`, `PressRegime`, `SeasonPhase`, `TransferWindowState`).
   - **Branded IDs:** Wrap primitive IDs (`ClubId`, `PlayerId`, `FixtureId`, `ContractId`, `SeasonSeed`) so mixing a `PlayerId` with a `ClubId` fails to compile.
   - **Structural cardinality:** A starting lineup is `{ priv gk: PlayerId, priv outfield: [OutfieldSlot; 10], priv bench: Vec<PlayerId> }`—never a raw `Vec<PlayerId>` that might hold 9 or 12 players or zero goalkeepers.
   - **Fixed-point determinism:** Use integer basis points (`10_000 == 100%`), milli-xG (`1_000 == 1.000 xG`), and integer EUR (`i64`) inside `sim`. Never use `f32`/`f64` for simulation probabilities, table tie-breakers, or financial ledgers.

4. **Functional Core, Imperative Shell (Compiler-Enforced)**
   - **`packages/sim` (`caps: []`):** Pure domain types, parsers, tactical trigger evaluator, spatial possession match engine, and 38-round season/transfer state machine. Zero I/O, zero system clock, zero OS entropy, zero env vars. Randomness enters **only** as an explicit `mut rng: std.rand.Rng` value derived deterministically from `(SeasonSeed, trial_index, stream_tag)`.
   - **`packages/bench` (`caps: []`):** Application service orchestrating 100-season Common Random Numbers (CRN) benchmark runs and declaring narrow consumer `service` ports (`ManagerAgent`, `TelemetrySink`, `DatasetSource`).
   - **`packages/adapters` (`caps: [.Clock, .Fs, .Net, .Env, .Stdio, .Random, .Scheduler]`):** Concrete `layer` implementations (LLM HTTP client, TOML/JSON dataset loader, baseline heuristic agent, JSONL/Parquet telemetry writer, `pkg/tui` terminal UI).
   - **`packages/touchline`:** Thin CLI composition root (`pub fn main() -> u8`) that parses CLI/config once, wraps secrets in `std.Redacted`, wires `provide { ... }`, and exits cleanly.
   - **Hard rule:** **Never** add any capability to `caps: []` in `packages/sim/package.blood` or `packages/bench/package.blood`.

---

## 2. Blood `v0.0.28` Language Cheat-Sheet (Preventing Hallucinations)

Before writing helpers, discover stdlib and package signatures offline:
```bash
export PATH="$HOME/.blood/bin:$PATH"
blood guide std
blood map --sig 'std.rand.*'
blood show --docs std.rand.Rng.below
blood pkg search <keyword>
```

### Critical Syntax & Ownership Rules

| Concept | Correct Blood `v0.0.28` | WRONG (Will Not Compile or Fails Lint) |
|---|---|---|
| Files & namespaces | `namespace sim.domain` at top; refer to other namespaces via `sim.tactics.PressRegime` | `import`, `use`, `mod`, or `::` (`sim::domain::ClubId`) |
| Comments | `//` inline, `///` docstrings | `/* block comments */` (rejected by parser) |
| Local mutability | `let total: u64 = 0` then `total += 1` | `let mut total = 0` (`old_syntax` error) |
| Parameter modes | Read borrow: `x: T`; Exclusive mutate: `mut x: T` + call `f(mut x)`; Transfer: `move x: T` + call `f(move x)` | `&T`, `&mut T`, or omitting `mut`/`move` at the call site |
| Dot-call mutability | `rng.below(100)`, `vec.push(item)` (receiver `mut` is automatic on dot calls) | `mut rng.below(100)` |
| Copy vs Clone | `@derive(Copy, Eq, Show)` on all-`Copy` structs/enums (required by `lint[unmarked_copy]`); `.clone()` is built-in structural | `@derive(Clone)` or `impl std.Clone` (refused by compiler) |
| Sealing invariants | `pub struct Verified { priv inner: u64 }` (`priv` fields seal construction, `..` updates, and patterns to exact `(package, namespace)`) | `@sealed` on user structs (`unbound_name: sealed`) |
| Refinement types | `pub type Rating = u8 where self >= 1 && self <= 99`; runtime parse with `Rating.check(n)` -> `Option<Rating>` | Manual `if n < 1 \|\| n > 99` scattered across callers |
| Enum variants | Expressions require leading dot or enum prefix: `.Some(x)`, `.None`, `.Ok(x)`, `.Err(e)`, `.HighPress` | Bare `Some(x)`, `None`, `Ok(x)`, `Err(e)` in expressions |
| Failures & tail `?` | `fn parse(s: str) -> Item fails { ParseError } { helper(s)? }` (`?` is **mandatory** even on tail calls!) | Omitting `?` on a tail call to a `fails` function, or `catch { _ => ... }` silent swallow |
| Casts | `x.to_u64()`, `x.to_i32()`, `x.to_u8()` | `x as u64` (`as` does not exist) |
| Strings | `"club ${club.raw} scored $goals"`, `s.push(more)` | `"a" + "b"` (`+` on `str` does not exist) or `"$club.raw"` |
| Collections | `[]`, `Map.new()`, `Set.new()`, `v.len()`, `v.get_view(i)` (`Option<view T>`), `for x in v`, `for x in mut v` | `v.get(i)` when borrowing (clones!), `v.iter()`, `v.first()`, `v.last()` |
| Closures | `xs.sort_by { a, b => a.cmp(b) }`; type `A -> B` or `(A, B) -> Ordering` | Rust pipe `\|a, b\| a.cmp(b)` |
| Stateful loops | `loop (i: u64 = 0, acc: u64 = 0) { if i == n { break acc }; continue(i + 1, acc + i) }` | Unbounded recursion (no guaranteed TCO) |
| Services & DI | `pub service Port { fn op(x: T) -> U fails { Err }; }` -> `pub layer Impl: Port { ... }` -> `provide { Impl } { ... }` | Global singletons, module mocks, or spy frameworks |
| Sibling `priv` helpers | Free `priv fn helper(...)` is callable from sibling `*_tests.blood` in the same `(package, namespace)` | `priv fn Type.method(...)` called from another file (file-local only!) |

---

## 3. Task Execution Protocol & Mandatory Quality Gates

Each task in [`docs/ROADMAP.md`](docs/ROADMAP.md) is scoped to **one cohesive topic**. Do not bundle unrelated refactors or drive-by edits in the same diff.

### Step-by-Step Workflow for Implementing Agents

1. **Read context first:** Read [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for the target module's contract, invariants, and data model, plus the exact task specification in [`docs/ROADMAP.md`](docs/ROADMAP.md).
2. **Inspect live signatures:** Run `blood map --sig packages/<pkg>` before writing code so you reuse existing types and companion functions cleanly.
3. **Encode invariants at Rung 1 (Types):** Define refinement types, sum types, and `priv`-field proof structs + boundary parsers first.
4. **Write tests alongside code (`*_tests.blood`):**
   - Do **not** write tautological tests restating constants.
   - Write behavior tests exercising public module functions and `provide { ... }` service seams.
   - Write seeded property tests (`test "..." (seed: u64, mut tape: std.Tape) { ... }`) for parsers, state machines, schedulers, probability bounds, and conservation laws (e.g., total league points/goals, budget conservation, 11-player pitch invariants).
5. **Run all four verification gates before finishing:**

```bash
export PATH="$HOME/.blood/bin:$PATH"
blood check --all-errors
blood test --all-reaching
blood lint
blood build touchline.main -o ./bin/touchline
```

A task is **not complete** until:
- `blood check --all-errors` prints `ok: check`,
- `blood test --all-reaching` passes with `failed=0 refused=0`,
- `blood lint` prints `ok: 0 lint findings` (zero errors, zero warnings, zero advice),
- `blood build touchline.main -o ./bin/touchline` succeeds, and
- Self-audit confirms: deep module interface, zero leaked wire DTOs, zero boolean flags, zero duplicated derived state, and `caps: []` untouched in `sim` and `bench`.

---

## 4. Git & Commit Discipline (Mandatory Model Attribution Trailer)

- **One cohesive topic per commit:** Separate structural refactors from behavioral additions. Never use `"and"` to join unrelated changes in a commit subject.
- **Enable mechanical hook gate on fresh clones:**
  ```bash
  git config core.hooksPath .githooks
  ```
- **Mandatory `Co-Authored-By` model trailer:** Every commit **must** end with a `Co-Authored-By:` trailer naming the exact LLM model that authored the commit in standard RFC 5322 `Model Name <email>` syntax (enforced mechanically by [`.githooks/commit-msg`](.githooks/commit-msg)). Read your exact runtime model identifier from your active system prompt or harness configuration—never guess an older model name from pre-training priors (ask the user if the harness hides your model name):
  ```text
  sim: implement financial ledger and contract wage cap invariants

  Enforce non-negative transfer budget slack and derived weekly wage totals
  in sim.domain without caching redundant totals.

  Co-Authored-By: <Exact Model Name> <noreply@provider.example>
  ```
  Examples of valid trailers:
  - `Co-Authored-By: Gemini 4 Carbon <noreply@google.com>`
  - `Co-Authored-By: Claude Sonnet 4.6 <noreply@anthropic.com>`
  - `Co-Authored-By: GPT-5 Mini <noreply@openai.com>`
