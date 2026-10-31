# R source files

`prng.R` implements unsigned-word xoshiro128** seeding and transitions, GF(2) jump-ahead, batched uniform generation, the polar normal transform and deterministic cached streams, including bootstrap uniforms. It independently regenerates the page's streams without reading page draws.

`oracle.R` defines input parsing and refusal rules for each page version, JavaScript-compatible arithmetic/formatting helpers, discounting, the independent simulation oracle and closed-form normal-normal quantities. It also wraps voi/BCEA EVPI and voi regression methods for package comparisons.

`compare.R` loads the corpus and captures, checks keyed coverage and page versions, obtains cached or newly computed oracle results, and compares numerical, display, plot, structural and input outputs. It writes `checks.csv` and per-quantity `summary.csv` under the variant's results directory and prints tier totals.

`study_runs.R` obtains the BCG and Egger study data from metadat, computes effects and DL fits using metafor, excludes ISIS-4 from the worked example, and writes `corpus/study_runs.json` and `corpus/study_meta.json`. Study and summary runs carry the preregistered economic inputs and per-patient variance definition.

`versions.R` enforces R and package version pins, requires jsonlite, and permits the initial metafor/metadat pinning only when `METAVOI_PIN_NOW=1` is explicitly set. Subsequent mismatches stop validation.

`install_lane_packages.R` is a separate setup script for an authorised installation into `METAVOI_RLIB`. It installs missing packages and attempts pinned voi/BCEA versions from CRAN archives when needed; it is not part of the validation run.

The root `validate.R` loads version checks and comparison code, accepts capture paths as arguments (defaulting to the original summary), and exits nonzero on a refused validation or any failed check. All scripts resolve the archive root and library through the common bootstrap convention.
