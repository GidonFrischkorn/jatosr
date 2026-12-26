# jatosr 0.1.0

First release: an R client for the JATOS REST API, from credentials to an
analysis-ready dataset. The JATOS retrieval workflow is modelled on the
smartr package by Chenyu Li.

* `jatos_set_credentials()` stores the API token in the credential store of the
  operating system, through the keyring package, and the server's URL in a
  configuration file under `tools::R_user_dir()` (or `JATOSR_CONFIG_DIR`).
  No token is written to disk in the clear. Optionally under a named profile,
  so several servers or accounts can live side by side
  (`jatos_list_profiles()`, `jatos_has_credentials()`, `jatos_token_info()`).
* `JATOS_TOKEN` and `JATOS_HOST` (or a named profile's pair) are still read, and
  take precedence over the credential store, so continuous integration,
  containers and cluster jobs inject the token the way they inject any secret.
* `jatos_connection()` builds a connection that carries the profile name, the
  host and an opaque session id — never the token, which stays in the session
  and is fetched only inside the request builder. So a connection can be
  serialised, cached by knitr or stored by targets without writing a secret to
  disk, and no print, message or error can show one. This relies on `httr2`
  1.2.0 or later, which no longer serialises a redacted header.
* `jatos_forget_credentials()` drops what the session remembers about a
  profile (or all of them): the cached token, the remembered token expiry
  (with the record that the expiry warning was shown) and the record that the
  host warning was shown. A token rotated outside R no longer needs a
  restart; the 401 hint points to it. The credential store, the profile
  configuration and environment variables are not touched. A connection
  labelled with the credential store fetches its token from there again; one
  whose token was typed at a prompt fails with `jatosr_no_token` until
  `jatos_connection()` is called again, and never falls back to
  `JATOS_TOKEN`.
* The session token cache is keyed by profile and host, and a token from the
  credential store that is about to go to a host other than the one recorded
  for its profile (through `JATOS_HOST`, `host =`, or a connection object
  that is resolved again at its next request) warns once per profile and
  host. It is a warning only: the token is still sent. A token from
  `JATOS_TOKEN` or `token =` is not checked.
* Two R sessions writing `profiles.json` at the same time no longer lose one
  of the two changes: the read-modify-write takes a lock, a stale one is
  broken, a lock is removed only by the session that took it, and a writer
  that cannot get it gives up with an error.
* The project `.Renviron` named by `jatos_credentials_sitrep()` and
  `jatos_remove_credentials()` is looked up in the directory R was started in
  rather than the current working directory.
* A host with a username or password (`https://user:pw@host`) is refused with
  class `jatosr_bad_argument`, and never printed, in any spelling of the
  scheme and in the listings, the credentials report and its `.Renviron` lines; so is a
  host that curl would read differently from how it is written. The
  plain-`http://` warning
  compares the parsed hostname, so `http://localhost.example.org` warns and
  `http://[::1]` does not. Error text from a server is scrubbed of
  `Bearer` values that look like a credential and of the `jap_` prefix in
  any case.
* `jatos_credentials_sitrep()` reports which of the three places each profile's
  host and token would be taken from, without printing a token, and names an
  `.Renviron` file whose variables take precedence over the credential store.
* `jatos_remove_credentials()` deletes one profile from the credential store and
  the configuration again, keeping every other profile. It asks first, and
  where no prompt can be shown it stops rather than deleting; a script passes
  `confirm = FALSE`.
* `jatos_studies()`, `jatos_study()`, `jatos_components()`, `jatos_batches()`,
  `jatos_batch()`, `jatos_groups()` and `jatos_study_log()` list what the token
  can see, by id or uuid.
* `jatos_results_metadata()` returns result metadata as a tibble with one row
  per component result, with `jatos_flatten_metadata()`, `jatos_url_query()`
  and `jatos_study_results()` (one row per run) to reshape it. Handing that
  tibble back to `jatos_flatten_metadata()`, the one metadata function that
  takes the parsed server answer rather than the tibble, is refused by name
  instead of failing inside the package; the refusal in the other direction
  names `jatos_flatten_metadata()` as the way across.
* `jatos_filter_metadata()` selects runs by state, worker type, start time and
  explicit exclusions before anything is downloaded.
* `jatos_download_results()` and `jatos_download_files()` fetch result data and
  participant uploads incrementally into a local cache, skipping what is already
  there and reporting a per-row status; `jatos_cache_status()` summarises the
  cache batch by batch and `jatos_read_metadata()` rebuilds the metadata from
  it offline, both for every batch or for those named in `batch_id`.
* `jatos_result_files()` lists the files participants uploaded, one row per
  file with the component result it belongs to, before `jatos_download_files()`
  fetches them.
* `jatos_import_results()` unpacks a results zip exported from the JATOS GUI
  into the same cache layout, so data that never came through the API can be
  used with the rest of the package.
* A zip, downloaded or imported, with an entry whose name would leave the
  target directory (a `..` component or an absolute name) is refused before
  anything is extracted. `utils::unzip()` itself skips such an entry only from
  R 4.5.1 on.
* `jatos_read_results()` reads the cached jsPsych files into one trial-level
  tibble with the run's metadata joined to every row, `jatos_read_json()` reads
  a single file, and a `reader` argument handles other formats such as PsychoJS
  csv.
* A result file in the incremental chunk format (one `{"_chunk", "rows_from",
  "rows_to", "rows"}` object per line) is refused with an error of class
  `jatosr_chunked_result` by `jatos_read_json()`, `jatos_read_results()` and
  `jatos_export_results()`, instead of being read as a table of chunk
  bookkeeping; with `on_error = "skip"` the file is skipped.
  `jatos_extract_fields()` gives such a file `NA` and the status `chunked`.
  Reading the format is planned for a later release.
* `jatos_extract_fields()` pulls scalar JSON fields (a participant code, a
  condition) out of the result files without parsing them in full.
* `jatos_write_results()` saves the dataset as `.rds`, `.csv`, `.csv.gz`,
  `.tsv`, `.parquet` or `.RData` (one file per component on request, with
  the component in the file and object names), and `jatos_write_raw()` copies
  the raw result files under names taken from a metadata column, refusing a
  name that could leave the directory.
* `jatos_export_results()` runs the whole pipeline in one call and writes the
  trials, the study-result table and a provenance record; `download = FALSE`
  rebuilds the same dataset from the cache with no network access. `reader`,
  `split`, `coerce` and `on_error` are passed to `jatos_read_results()`, so a
  column whose type differs between files or a file that cannot be read need
  not stop the export.
* The provenance record of `jatos_export_results()` names files relative to
  its own folder (a file outside it by name alone), so it no longer carries
  the home directory into a data deposit. The help pages and the vignette now
  say that the cache and every export hold participant identifiers.
* `jatos_export_study()` and `jatos_export_archive()` download the study
  archive and the full results archive for a data deposit.
* `jatos_create_study_codes()`, `jatos_study_code()`,
  `jatos_activate_study_code()`, `jatos_deactivate_study_code()` and
  `jatos_study_links()` manage study codes and build the run URLs.
* Three vignettes: `vignette("jatosr")` walks the whole pipeline,
  `vignette("credentials")` covers tokens and profiles, and
  `vignette("developer-notes")` documents how the package is built.
* `jatos_set_credentials()` puts the profile's entry in the configuration
  back as it was when the credential store refuses the token, and says so
  (class `jatosr_keyring_write_failed`), instead of leaving a host without a
  token behind the error of the store. On a machine without a
  persistent store it names the command that creates a file keyring there,
  `keyring::backend_file$new()$keyring_create("system")`.
* `jatos_credentials_sitrep()` starts with the jatosr, keyring, R and
  operating system versions, and the commit of a package installed from
  GitHub, so its output can go into a bug report as it is.
* The examples of the offline functions (reading, extracting, writing,
  importing, the cache status) run on a small synthetic cache shipped under
  `inst/extdata/`; the examples that need a server or the machine's
  credential store say so in a comment.
* Built against a mock of the OpenAPI spec, then run against a real JATOS
  reporting `apiVersion` 1.0.1, which disagrees with that spec in five places;
  the test suite also runs a second mock profile that
  answers the way that server does. The changes that followed are the next
  items.

* `jatos_token_info()` reads a token with no expiry as `expires = NA` again
  when the server spells "never expires" as `expirationDate: 0` rather than
  as an absent field. It used to report `1970-01-01`, which then made the
  next `jatos_connection()` of the session warn that a working token had
  expired. A past expiry that the server's own `isExpired` calls false
  no longer warns at all, whatever sentinel a future version invents.
* `jatos_set_credentials(check = TRUE)` no longer prints `for "NA"` on an
  API version that sends no `username` field.
* Request errors carry the server's own sentence when it arrives as
  `text/plain` rather than as JSON — every error body of that server does.
  Token-shaped strings are scrubbed out of any server text before it
  becomes part of a message, so the guarantee that no token reaches a print,
  message or error path does not depend on the server's discretion.
* A 404 tells the two cases apart: a route this JATOS does not have (an
  endpoint added in a later version) no longer says "check the id", and
  `jatos_batches()` names `jatos_studies(with_batches = TRUE)` as the way
  round it. Both it and `jatos_groups()` document which servers have the
  endpoint.
* Request errors name the credential profile and host they used, which is
  the fact that identifies a call aimed at the wrong one of two accounts on
  one server.
* A failed credential lookup names the profiles that are configured, instead
  of only advising how to create a default one that the setup deliberately
  does not have; `jatos_list_profiles()` documents that `active` is `FALSE`
  in every row when no profile is selected.
* The `check_cache_layout()` refusal says that nothing in the directory was
  read or changed, and names `jatos_export_archive()` as the way to get the
  zip that `jatos_import_results()` wants.
* The errors of the credential, argument, cache and metadata layers carry a
  condition class (`jatosr_no_token`, `jatosr_file_exists`,
  `jatosr_bad_argument` and ten more, listed under `?jatosr`), so a script
  can handle one kind with `tryCatch()` and let the rest through. Errors
  from the server keep the `httr2` classes.
