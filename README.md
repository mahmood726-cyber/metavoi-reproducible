# Value of information from a meta-analysis in the browser: validation of MetaVoI against the R packages voi and BCEA

## Validated page

Subject: `app/metavoi.html` of https://github.com/mahmood726-cyber/metavoi at commit `95860bb0f4e524650a84003f0737f0da2c2553ed` (`app/original/`). MetaVoI is not in allmeta. The fixed snapshot (`app/fixed/`) is branch `f1000/p38-metavoi`, commit `b082ab8` (tests `aed8f0f`), not merged; `app/fix.patch` reproduces it from the original bytes. Related allmeta series release: <ALLMETA_RELEASE>; DOI <ALLMETA_RELEASE_DOI>.

The page runs without installation but loads Plotly 2.35.0 from a CDN, so charts need network access. The numerical captures run the shipped inline page script in Node's `vm`, with a simulated DOM and a Plotly recording stub (`harness/`). Real Edge screenshots are a separate figure workflow.

## What is validated

The decision is to treat when effect is below MCID, with net benefit MCID minus the new effect and zero for no treatment. The predictive variance is SE squared plus tau squared. The study-level fit uses DerSimonian-Laird. The independently implemented R oracle regenerates xoshiro128** uniforms and polar-method normal draws (`R/prng.R`, including GF(2) jump-ahead); it never reads app draws.

The preregistered corpus comprises 180 grid configurations, 3 built-in examples, 10 probes (8 summary-mode, 2 study-level) and 2 worked-example configurations (195 page runs; the 191 summary-corpus runs are in `captured/*_summary.json`, the 4 study-corpus runs in `captured/*_study.json`). Package examples check the R oracle chain. The worked example is intravenous magnesium before ISIS-4, using `dat.egger2001` with ISIS-4 excluded, and illustrative economic assumptions. Inputs are recorded in `corpus/study_runs.json`, run `W_summary`; per-patient variance is total randomised divided by total inverse-variance information.

Tier A checks observable arithmetic, curves, exports, cards and rules against independent regenerated draws, with relative tolerance 1e-9 for full-precision quantities and exact strings/discrete outputs. Rounded displays use the preregistered formatting and rounding-boundary rule. Tier B compares normal-normal closed forms within Monte Carlo error; exported EVPI includes half a last-digit allowance. Tier C compares voi regression methods for E and W only, using the preregistered relative-plus-Monte-Carlo tolerance. Tier D covers structural properties, input refusal and per-patient units. See the parent `PREREG.md` for the design and observability amendment.

Gate output (2026-10-31, R 4.6.0, node baseimage): original 448,045/452,673 checks pass; fixed 452,569/452,672. Per-tier counts are in `expected/paper_values.json`, copied from `results/<variant>_summary/summary.csv`. The fixed page's 103 failures are root-caused in PREREG amendment A3 (60 tier-B rows where the Monte Carlo estimate is exactly 0 with zero sample MCSE; 43 per-study `study.vi.ni` rows that cannot hold on real data); the gate code and tolerances were not changed after the result.

## Reproduce

Use R 4.6.0, voi 1.0.3, BCEA 2.4.83, metafor/metadat versions pinned in `R/pinned_versions.csv`, and jsonlite; set `R_ENVIRON_USER=NUL` and `METAVOI_RLIB` to the installed library. Node 24 is required for page captures and Python 3 for the standard-library archive verifier. From the archive root:

```text
Rscript validate.R
python analysis/verify_archive.py
```

The current `validate.R` entry point defaults to the original summary capture. To compare complete captures for each variant, first generate the study corpus, then capture both pages and supply each capture to the gate:

```text
Rscript R/study_runs.R
node harness/run_page.js app/original/metavoi.html corpus/corpus.json corpus/__none__.json captured/original_summary.json
node harness/run_page.js app/fixed/metavoi.html corpus/corpus.json corpus/__none__.json captured/fixed_summary.json
node harness/run_page.js app/original/metavoi.html corpus/study_runs.json corpus/__none__.json captured/original_study.json
node harness/run_page.js app/fixed/metavoi.html corpus/study_runs.json corpus/__none__.json captured/fixed_study.json
Rscript validate.R captured/original_summary.json captured/original_study.json
Rscript validate.R captured/fixed_summary.json captured/fixed_study.json
```

The R gate checks versions, capture hashes and keyed coverage, and writes checks and per-quantity summaries under `results/`. Its reusable oracle caches are under `cache/`; remove those caches before a fresh-reference run. Historical original failures are expected; their counts must agree with the paper ledger. Fill the ledger from the latest summary for each variant, aggregating quantity rows by tier. Do not infer counts from this README.

`python analysis/verify_archive.py --write` regenerates `SOURCE_SHA256.json`; the default verifies it without rewriting. The inventory covers tracked sources (all source files in an export without Git metadata), excluding the inventory itself, `results/`, `cache/`, Python bytecode and Edge's temporary profile. The verifier also pins page hashes, replays the unified patch in Python, checks paper counts against the latest variant summaries, rejects absolute user paths (logs use `<LANE>`), and checks release placeholders. It fails while paper counts remain `TO_FILL`.

Figure scripts are provided for the manager to run after generating W and its capture:

```text
node figures/capture.js
python figures/totif.py
python figures/check_figures.py
python figures/check_figures.py --plant
```

Capture uses Edge headless, a device scale factor of 3, the W_summary inputs and the decision, EVPI and trial-planning panels. It records page hash, browser version, timestamps, inputs, report JSON and stat-card text. Conversion requires Pillow and writes RGB LZW TIFFs at 300 dpi with width at most 3000 pixels, then reopens and checks them. Figure checks compare report fields and card text against the Node capture; `--plant` deliberately changes a numeric field and must exit nonzero. Figures were captured on 2026-10-31 (Edge 155.0.4283.62; `figures/capture_log.json`, `figures/tif_check.json`); the Edge profile is deleted after capture.

## Faults found and fixed

| Fault | Original behavior | Fixed behavior |
|---|---|---|
| F1 | normalCDF mixed erf coefficients with exp(-x^2/2) | Consistent normal-CDF evaluation |
| F2 | parseInt truncated population/k inputs | Numeric parsing and validation preserve valid scientific notation |
| F3 | Horizon below a year silently became zero years | Refuses a sub-year horizon |
| F4 | Independent streams produced nonzero residual EVPPI(tau2) at tau2=0 | Enforces the zero-heterogeneity identity |
| F5 | Per-patient variance label and study-mode units were inconsistent | Labels and computes per-patient variance consistently |
| F6 | Entropy used the wrong preposterior variance | Corrected preposterior variance |

Fault-specific node tests (metavoi branch `f1000/p38-metavoi`, `tests/app/test_page_fixes.js`, T1-T7): original page 0/7 pass, fixed page 7/7 (re-run 2026-10-31). See `app/fix.patch` for exact code changes.

## Limits

Browser scope is Edge only; Node captures do not establish browser rendering, accessibility or download correctness. Tier C regression methods cover E and W only. Bootstrap, dominance and entropy are validated as the page's algorithms, not endorsed as decision methods. The decision model (single linear net benefit, tau squared fixed at its estimate, DL only) is not claimed adequate for an application. GRADE mapping is the app's heuristic. The Python engine in the upstream repository is outside scope. Versions, provenance and unfinished counts must be resolved before claiming an archive pass.
