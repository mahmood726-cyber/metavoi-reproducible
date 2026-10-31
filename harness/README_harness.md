# MetaVoI Node harness
Use Node.js v24; both CommonJS scripts use only Node built-ins.
Generate the 180 grid, three example, and eight probe runs with node corpus/make_corpus.js.
Run node harness/run_page.js <page.html> <corpus.json> [<study_runs.json>] <out.json>.
An existing study_runs.json beside the corpus is included automatically when no explicit path is given.
The single inline page script is extracted verbatim and executed unchanged in a fresh VM context per run.
The minimal DOM parses actual HTML tags, IDs, classes, attributes, values, and leaf text; unknown IDs throw.
It simulates events, clicks, text/HTML escaping, child operations, styles, clipboard fallback, and synchronous timers; it does not render CSS.
Node supplies TextEncoder and Web Crypto; Plotly captures structured clones with typed arrays converted to arrays.
After up to 200 event-loop turns, JSON records reports, cards, plots, alerts, page SHA-256, and Node version; errors fail the command.
