## Release summary

First submission of jatosr 0.1.0, an R client for the REST API of JATOS
(Just Another Tool for Online Studies).

## Test environments

* local: macOS 27.2.1, R 4.6.1 (aarch64-apple-darwin23), 2026-12-27,
  on `develop` at f66eebd.
  `devtools::check(remote = TRUE, manual = TRUE)`: 0 errors, 0 warnings,
  1 note (CRAN incoming feasibility: "New submission"); examples, tests
  (2812 expectations pass, 0 fail, 0 warnings, 1 skip: the parquet branch,
  arrow is not installed) and vignettes run; the PDF and HTML manuals build.
  R 4.6.1 is no longer the release: R 4.6.2 (2026-10-29) is, R-oldrel is
  4.5.3 and R-devel is 4.7.0. TODO Gidon: re-run the local check on R 4.6.2
  before submission.
* GitHub Actions (2026-12-26, `develop` at f66eebd), notes treated as
  errors: macOS and Windows on R-release, Ubuntu on R-release (R 4.6.2),
  R-devel (4.7.0) and R-oldrel-1 (4.5.3) all pass. Ubuntu on R 4.1.3, the
  declared minimum, passes with 1 note: arrow (Suggests) needs R >= 4.2 and
  is not installed there, so its tests skip.
* win-builder R-devel, `devtools::check_win_devel()`: TODO Gidon, paste the
  result here.
* win-builder R-release, `devtools::check_win_release()`: TODO Gidon, paste
  the result here.
* R-hub, `rhub::rhub_check()` (at least the Linux and Windows platforms):
  TODO Gidon, paste the result here. `rhub::rhub_doctor()` (2026-12-26)
  reports the package ready: the workflow file is on the default branch and
  active.

## R CMD check results

0 errors | 0 warnings | 1 note on the local check above: "New submission",
the note the incoming check adds to every first submission.

## Notes for the reviewer

* No example, test or vignette reaches the network. Every HTTP call in the
  test suite is served by `httr2::local_mocked_responses()` from fixtures
  under `tests/testthat/fixtures/`.
* The examples of the offline functions (`jatos_read_json()`,
  `jatos_read_results()`, `jatos_read_metadata()`, `jatos_cache_status()`,
  `jatos_extract_fields()`, `jatos_write_results()`, `jatos_write_raw()`,
  `jatos_import_results()`, and the metadata helpers) run on a small
  synthetic cache shipped under `inst/extdata/`, and write into `tempdir()`
  only, removing what they wrote.
* The 23 examples in `\dontrun{}` cannot run on a check machine, and each
  says why in its first line: 19 need a JATOS server and a personal API
  token (`# needs a JATOS server and a stored API token`), and 4 read or
  change the machine's credential store (`# lists the machine's credential
  store`, `# changes the machine's credential store`), which on a check
  machine could prompt to unlock a keychain.
* No example, test or vignette touches a real credential store. The
  examples that would are the four in `\dontrun{}` above. The test suite
  forces keyring onto its `env` backend, which keeps values in environment
  variables for the life of the session, and sets `JATOSR_CONFIG_DIR` to a
  directory in `tempdir()`; an internal guard aborts if a test reaches any
  other backend.
* Nothing is written outside `tempdir()` by examples, tests or vignettes.
  The only files the package writes at all, outside paths the user names,
  are the API token, into the credential store of the operating system, and
  the server's URL, into `tools::R_user_dir("jatosr", "config")` — both only
  when the user calls `jatos_set_credentials()` or
  `jatos_remove_credentials()`. Writing the server's URL takes a lock, a
  directory `profiles.json.lock` next to `profiles.json`, for the duration of
  the write. Tracing the lock path while the tests ran showed it under the
  temporary configuration directory every time; the examples and the
  vignettes never take it (their calls that would are in `\dontrun{}` or
  `eval = FALSE`).
* The test suite asserts that no token reaches a print, message, error or
  saved file (including decompressed `rds` and `RData`); those tests run on
  CRAN. One further test greps the package sources for token-shaped
  literals; it needs the source tree and is developer-side
  (`skip_on_cran()`).
* The vignette output shown in `vignette("jatosr")` and
  `vignette("credentials")` was produced against the mocked server; all
  server chunks are `eval = FALSE`.
* `httr2 (>= 1.2.0)`: from 1.2.0 on, httr2 does not serialise redacted
  headers (httr2 NEWS), which a test relies on: a request object saved with
  `saveRDS()` holds no token. `keyring (>= 1.4.0)`: from 1.4.0 on, keyring
  selects its file backend by default only when a file keyring exists
  (keyring NEWS). On a machine without a system keyring the default is then
  the `env` backend, on which `jatos_set_credentials()` refuses with
  instructions, as `vignette("credentials")` describes.
* `keyring` is in Imports because it is the default place a token is kept,
  not an extra. It installs without a system keyring present, and
  `jatos_set_credentials()` refuses, with instructions, rather than
  pretending to store a token that would not persist.
* `arrow` is in Suggests and guarded by `rlang::check_installed()`; the
  parquet tests skip when it is not installed and run on GitHub Actions,
  where it is.
* `urlchecker::url_check()` (2026-12-26): "All URLs are correct!" (9 URLs).
  The repository is public.
* `spelling::spell_check_package()` (2026-12-26): "No spelling errors found"
  against `inst/WORDLIST` (`Language: en-GB`).
* The Description names the 'smartr' package (Chenyu Li, MIT,
  <https://github.com/chenyu-psy/smartr>, not on CRAN) because the JATOS
  retrieval workflow is modelled on its JATOS functions. No code is copied or
  derived from it: jatosr was written anew, and none of the 183 distinct code
  lines of `smartr/R/jatos-helper.R` (at least 25 characters, whitespace
  ignored) occurs in `R/`. For that reason Chenyu Li is not in
  `Authors@R`; he was consulted and agreed that an acknowledgement is
  sufficient.

## Open before submission (Gidon)

* TODO Gidon: three checks against a live JATOS server are still open and do
  not affect the check, but should be run once before submission: `data.size` grows
  after `jatos.appendResultData()`; `POST /results/data` accepts
  `componentResultIds` in the body; the zip entry names of
  `POST /results/data`, `POST /results/files` (the `files/` folder) and
  `POST /results`. The download refuses an answer that is not a zip file
  loudly, so the live test cannot corrupt a cache.
