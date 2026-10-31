# PREREG — paper 38, MetaVoI browser app vs R (voi 1.0.3, BCEA 2.4.83, closed form)

Written 2026-10-24, BEFORE any app output or R result was produced. Any later change is appended under "Amendments" with a date and
reason; nothing above that line is edited after the first gate run.

## Subject under test
- Page: `app/metavoi.html` from https://github.com/mahmood726-cyber/metavoi, branch master, commit
  95860bb0f4e524650a84003f0737f0da2c2553ed ("original page"). The app is not in allmeta (checked: no metavoi folder in allmeta
  31e48df). Fixes, if any, go on branch `f1000/p38-metavoi` of the metavoi clone; the fixed page is compared with the same gate.
- How the page is run: Node.js loads `app/metavoi.html`, takes the inline `<script>` block exactly as the page ships it (no edits), and
  runs it against a simulated DOM. The external Plotly script (CDN) is replaced by a recording stub whose `newPlot(id, traces, layout)`
  stores its arguments: that is how full-precision curve values are read. Inputs are typed into the input elements and the page's own
  "Compute" button handler is clicked; outputs are read from (a) the Plotly traces/layout shapes, (b) `#report-json`, (c) `#report-text`,
  (d) the stat cards. Nothing inside the page's closure is exported or patched.

## Model the page implements (from the source; the R oracle reproduces it)
- Decision: treat iff effect < MCID. Net benefit per patient NB_treat = MCID − θ_new, NB_no = 0. θ_new ~ N(θ̂, V), V = SE² + τ².
- PRNG: xoshiro128** seeded as in the page, Marsaglia polar normal (second deviate discarded). Streams (seed): main draws 42 (50,000);
  EVPPI full 142, EVPPI θ 1142 (50,000 each); EVSI grid point i (0..17) 242+7i (50,000 pairs); tornado 1041 (2,000);
  dominance 72 (5,000); entropy 102 (8 × 500); bootstrap 71 (500 × 50,000 uniforms).
- The R oracle contains its own port of xoshiro128** + polar method; it does NOT read draws from the app.

## Corpus (fixed now)
1. **Grid G (180 decision configurations):** θ ∈ {−0.8, −0.3, −0.1, 0, 0.2} × SE ∈ {0.02, 0.1, 0.3} × τ² ∈ {0, 0.01, 0.1, 0.5}
   × MCID ∈ {−0.2, 0, θ (MCID at the estimate)}. Economic inputs rotate with the configuration index j = 0..179 (row-major in the order
   listed): population = {1, 10,000, 1,000,000, 50,000,000}[j mod 4]; horizon = {1, 5, 20}[j mod 3]; discount = {0, 0.035}[j mod 2];
   unit variance (the page's "within-study variance" field) = {0.5, 4, 50}[(j div 3) mod 3]; cost per patient = {0, 500, 5000}[(j div 9) mod 3];
   k = {2, 10, 40}[(j div 27) mod 3].
2. **Examples E (3):** the page's built-in BCG, Statins, SGLT2i examples, loaded by clicking their buttons.
3. **Probes P:** (a) τ² = 0 rows of G (60, already in G; the structural checks below are counted separately);
   (b) MCID at the estimate rows of G (60, already in G); (c) horizon 0.5 and 2.5 (BCG inputs otherwise);
   (d) population typed as "1e6" and "2.5e5" (BCG inputs otherwise); (e) SE = 0, τ² < 0, empty θ (must be refused with the page's
   message); (f) study-level mode with dat.bcg log risk ratios (escalc RR) and with dat.egger2001 log odds ratios excluding ISIS-4;
   (g) study-level mode with one study (must be refused).
4. **voi package examples V:** voi 1.0.3's `chemo_nb`/`chemo_pars` (or the package's shipped example objects of that name) are used
   ONLY to check the R oracle chain (voi::evpi vs BCEA EVPI vs the oracle's own EVPI formula on the same matrix); they cannot be entered
   into the page, whose model is normal–normal with one decision.
5. **Worked example W:** intravenous magnesium in suspected acute myocardial infarction — the trials pooled before ISIS-4
   (dat.egger2001 in metadat, ISIS-4 removed), log odds ratio of death, DerSimonian–Laird (as the page). Decision inputs fixed now:
   MCID = log(0.95) (treat if the odds ratio is below 0.95), population 100,000 patients/year, horizon 10 years, discount 0.035,
   cost per patient 2,000; per-patient variance σ² = Σ ni / Σ (1/vi) (ni = total randomised; the σ² at which the pooled trials'
   total information Σ 1/vi equals Σ ni / σ²) — the same definition is used in the specification probe (f). These are illustrative
   assumptions, stated as such in the paper. The historical fact used: ISIS-4 (58,050 patients) was nevertheless run.

## Quantities and references
| tier | quantity | R reference | tolerance |
|---|---|---|---|
| A exact | P(wrong), per-patient EVPI, population EVPI, discount factor | oracle port on regenerated draws; EVPI also voi::evpi and BCEA on the same NB matrix | 1e-9 × max(1,|R|) |
| A exact | EVPPI(θ) per patient and population; residual "EVPPI(τ²)" = max(EVPI_full − EVPPI(θ), 0); θ-fraction | oracle port; EVPPI(θ) also voi::evpi applied to the conditional NB (MCID − μ_i) | 1e-9 |
| A exact | EVSI(N) per patient and population, cost, net benefit at 18 N; optimal N; break-even N | oracle port | 1e-9; N exact |
| A exact | predictive density curve (200 points + boundary), NB bar values | dnorm | 1e-9 |
| A exact | tornado low/high deltas (8) | oracle port | 1e-9 |
| A exact | dominance grid, CDFs (2 × 300), CVaR, FSD/SSD flags, recommendation | oracle port | 1e-9; flags/strings exact |
| A exact | decision entropy, P(treat), entropy-reduction curve (8 × 2) | pnorm/log2 in R | 1e-9 |
| A exact | bootstrap mean, 2.5%/97.5% limits, 500 replicate values | oracle port | 1e-9 |
| A exact | DL meta-analysis in study-level mode (θ, SE, τ²) | metafor rma(method = "DL") | 1e-9 |
| A exact | discrete/string outputs: decision, GRADE label/recommendation, dominant parameter, verdict, refusals | rule in oracle | exact |
| A display | values exported rounded (report JSON toFixed, report text) | R value formatted the same way | string equality (if R value lies within 1e-9 relative of a rounding boundary, either neighbour accepted) |
| B closed form | EVPI, EVPPI(θ), EVSI(N) vs normal–normal closed forms (EVPI = sφ(d/s) + dΦ(d/s) − max(d,0), d = MCID − θ̂; s² = V for EVPI, SE² for EVPPI(θ), V²/(V + σ²/N) for EVSI) | R | |app − cf| ≤ 5 × MCSE + 1e-12; MCSE from the regenerated draws (Monte Carlo estimator, so 1e-9 does not apply) |
| C voi/BCEA methods | voi::evppi (gam) and voi::evsi (normal_known, gam) vs closed form, for E and W only | voi | |voi − cf| ≤ 0.05 × cf + 5 × MCSE (regression estimators are biased at finite sample; stated, not tuned) |
| D structural | τ² = 0 ⇒ residual "EVPPI(τ²)" exactly 0; EVSI(N) ≤ EVPI_cf + 5 MCSE; EVSI non-decreasing in N within MC error; MCID at estimate ⇒ EVPI_cf = s/√(2π) | definitions | exact / as stated |
| D specification | study-level mode: a new trial of N patients must have variance σ²/N with σ² per patient; probe (f) compares the page's implied trial variance with vi × ni from the data | definition | exact (pass/fail) |
| D inputs | probes (c), (d), (e), (g) | expected behaviour written in the probe table | exact |

### Probe expectations (fixed now)
| probe | expected (pass) | fail |
|---|---|---|
| (c) horizon "0.5" | refused with a message, or a discount factor > 0 used | population values silently 0 |
| (c) horizon "2.5" | discount factor = Σ_{t=0}^{1} (1.035)^−t (the page's whole-year convention, documented in the paper) | anything else |
| (d) population "1e6" / "2.5e5" | 1,000,000 / 250,000 used, or refused with a message | silently 1 / 2 |
| (e) SE "0" / τ² "−0.1" / θ "" | refused: "SE must be a positive number." / "tau2 must be non-negative." / "Pooled effect (theta) is required." | any result |
| (g) one study | refused: "Need at least 2 studies with valid yi, vi values." | any result |
| (f) study-level | θ, SE, τ² = metafor DL (1e-9); per-patient σ² used for EVSI = Σ ni / Σ (1/vi) (1e-9) | otherwise |

Tier C uses Monte Carlo/regression in R with fixed seeds (set.seed(2026)), 1e5 samples.

## Gate
- One command prints `N/N` for each tier and in total; exit status non-zero on any failure (fail-closed). Version checks fail-closed:
  R 4.6.0, voi 1.0.3, BCEA 2.4.83, metafor and metadat versions recorded at first install and asserted thereafter.
- Planted defects (each must make the gate FAIL, recorded with the failing count): (1) multiply one captured app value (EVSI at N = 100,
  BCG) by (1 + 1e-8); (2) delete one configuration from the captured app outputs; (3) bonus: flip one GRADE label.
- Counts reported for the original page and for the fixed page (if fixes are needed). Any app defect found: failing test first, root
  cause, fix, commit on the branch.

## Scope statements fixed now
- Validated: the page's arithmetic and Monte Carlo estimators given its own PRNG streams (tier A), their agreement with the closed form
  within Monte Carlo error (tier B), and with voi/BCEA (A for EVPI; C for regression-based EVPPI/EVSI).
- Not claimed: that the page's decision model (single linear NB, τ² fixed at its estimate, DL only) is adequate for a given
  application; browsers other than Edge; the Python engine in the same repository.

## Amendments
- A1 (2026-10-24, before any gate run or R run; reason: observability, found while writing the oracle). The unmodified page exposes
  per-patient EVPI, population EVPI, the discount factor, CVaR and P(treat) only as rounded displays/exports (report JSON toFixed,
  stat cards). For these quantities tier A is replaced by the "A display" rule (string equality with the R value formatted the same way,
  tie rule as above); nothing is recorded as an "unobservable" check. Tier B for EVPI uses the exported per-patient value with tolerance
  5 × MCSE + 5e-7 (half the last exported digit). Per-patient EVSI/EVPPI are recovered from the population traces by dividing by
  population × discount factor (R's values) only when population × df > 0; otherwise the population-scale value (0) is compared.
  All other rows of the table are unchanged.
- A2 (2026-10-31, after the first execution of analysis/test_prng.R and BEFORE any gate run; oracle implementation bug, not a method
  change). The first R run of the preregistered PRNG parity test FAILED: only 2,215 of 20,000 seed-42 uniforms matched the page.
  Root cause: in R/prng.R `xo_output`, `xo_rotl(...)*9 %% 2^32` parses as `xo_rotl(...) * (9 %% 2^32)` because R's `%%` binds
  tighter than `*`; the page (JavaScript, left-to-right) computes `(rotl*9) % 2**32`. The R port therefore returned k/2^32 plus an
  integer whenever rotl*9 >= 2^32. The Node development check (analysis/test_prng.js) had the correct precedence, which is why the
  earlier "60,000/60,000" figure (a Node-vs-Node check of the jump layout) did not detect it. Fix: bracket the product before the
  modulo; the PRNG cache tag was bumped from xo-v1 to xo-v2 so no stale stream can be reused (the cache was empty). After the fix:
  60,000/60,000 uniforms identical (R vector, R scalar and page), 5,000 normals within 2e-14. No tolerance, corpus or quantity changed.
- A3 (2026-10-31, POST-RESULT; interpretation only, the gate code and tolerances are NOT changed). The fixed page gate prints
  452,569/452,672 (exit 1). All 103 failures were root-caused:
  (a) 60 tier-B rows (EVPI 2, EVPPI(theta) 18, EVSI 40; 33 runs): in every one the page's Monte Carlo estimate is exactly 0 and equals
      the R oracle's estimate on the regenerated draws exactly (tier A passes), because no draw crosses the MCID; the sample MCSE is then
      0, so the preregistered tolerance 5 x MCSE (+1e-12, or +5e-7 for exported EVPI) collapses to its floor while the closed form is a
      positive tail value (largest 1.17e-6). This is Monte Carlo degeneracy of the preregistered tolerance, not an arithmetic defect.
  (b) 43 D-specification rows `study.vi.ni` (P_bcg_study 13, P_egger_study 15, W_study 15): compare.R tests, per study, that the page's
      sigma^2 / n_i equals the study's own v_i. That can hold only if every study had the same per-patient variance, so it fails for any
      page on real data (0/43 on the original page too). The preregistered probe (f) pass criterion, sigma^2 = sum n_i / sum(1/v_i), is the
      `unit.variance` row: fixed 3/3, original 0/3.
  These counts are reported as printed. Any statement that "no failures remain after excluding (a) and (b)" is a post-result
  reclassification and must be labelled as such.
- A4 (2026-10-31, POST-RESULT; figure tooling, outside the numerical gate). figures/totif.py failed on Pillow 12 (TIFF dpi returned as
  IFDRational, not JSON-serialisable): converted to float. figures/check_figures.py compared the page's wall-clock
  `truthcert.timestamp` for exact equality between the Edge and Node runs, so it could never pass and its `--plant` run failed for the
  wrong reason: the timestamp is now checked for presence and excluded from the equality test; every other report field is compared.
