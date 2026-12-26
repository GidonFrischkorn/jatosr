# Runs the tests the way CRAN runs them (NOT_CRAN unset, so every
# skip_on_cran() applies) on the source tree, writes per-test timings to
# cran-test-timings.csv, prints the slowest ten tests and exits with status 1
# when a test fails or the wall time is above the cap, so that growth shows
# here before CRAN sees it. Run from the package root:
#   Rscript .github/scripts/cran-budget.R
# Modelled on the script of the same name in bmm. Seconds throughout.
# Limit: only expectations inside test_that() are counted; one written at the
# top level of a test file and failing is not seen here (testthat's own run
# does not fail on it either). Keep expectations inside test_that().
#
# CAP: CRAN returns a package whose check takes more than 10 minutes, tests
# included. Three CRAN-mode runs on a developer machine (2026-12-26,
# develop at 18220d2, Apple silicon, R 4.6) took 22, 21 and 22 s (386 tests, 5 skipped).
# The cap is 4x the slowest of the three, rounded to 90 s: a hosted runner is
# slower than a developer machine and varies from run to run, so the cap
# catches a suite that has grown by a multiple, not a noisy run. Re-measure
# on the runner (the job uploads the timings) and tighten the cap once a
# few runs of it exist.
cap <- 90

Sys.unsetenv("NOT_CRAN")
Sys.setenv(TESTTHAT_PARALLEL = "false")

started <- Sys.time()
results <- testthat::test_dir(
  "tests/testthat",
  package = "jatosr", load_package = "source",
  reporter = testthat::ListReporter$new(), stop_on_failure = FALSE
)
wall <- as.numeric(difftime(Sys.time(), started, units = "secs"))

timings <- as.data.frame(results)
timings <- timings[, c("file", "test", "nb", "failed", "skipped", "error", "warning", "real")]
write.csv(timings, "cran-test-timings.csv", row.names = FALSE)
slowest <- head(timings[order(-timings$real), c("file", "test", "real")], 10)

summary_path <- Sys.getenv("GITHUB_STEP_SUMMARY", "")
if (nzchar(summary_path)) {
  lines <- c(
    "## CRAN-tier timings (NOT_CRAN unset, one worker)",
    "",
    sprintf(
      "Wall time %.0f s (cap %g s); %d tests, %d failed, %d errors, %d skipped.",
      wall, cap, nrow(timings), sum(timings$failed), sum(timings$error), sum(timings$skipped)
    ),
    "",
    "| file | test | seconds |",
    "| --- | --- | --- |",
    sprintf("| %s | %s | %.1f |", slowest$file, substr(slowest$test, 1, 80), slowest$real)
  )
  cat(lines, file = summary_path, sep = "\n", append = TRUE)
}

cat(sprintf(
  "\nCRAN-tier wall time %.0f s (cap %g s); %d tests, %d failed, %d errors, %d skipped\n",
  wall, cap, nrow(timings), sum(timings$failed), sum(timings$error), sum(timings$skipped)
))
print(slowest, row.names = FALSE)

failed <- sum(timings$failed) + sum(timings$error)
if (failed > 0) {
  cat(sprintf("\n%d test(s) failed or errored in CRAN mode\n", failed))
}
if (wall > cap) {
  cat(sprintf("\nCRAN-tier wall time %.0f s exceeds the cap of %g s\n", wall, cap))
}
if (failed > 0 || wall > cap) quit(status = 1)
