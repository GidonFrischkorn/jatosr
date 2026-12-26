# Read-only access to `.Renviron`, for the sitrep and the remover to say
# which file still defines a credential. Nothing here writes one.

read_renviron <- function(path) {
  if (!file.exists(path)) {
    return(character())
  }
  readLines(path, warn = FALSE)
}

# Does this .Renviron define any of `vars`? The package never writes such a
# line, but it has to recognise one: a variable set there silently wins over
# the credential store, so jatos_credentials_sitrep() and the remover name
# the file.
#
# The rule: optional leading whitespace, the name, optional whitespace, "=".
# Names are matched case-insensitively because Windows treats them that way,
# and the "=" anchor keeps `JATOS_HOST` from matching `JATOS_HOST_LAB_ADMIN`.
# `vars` holds environment variable names only, never regex metacharacters
# (see `profile_pattern`).
renviron_has_vars <- function(lines, vars) {
  if (length(lines) == 0) {
    return(FALSE)
  }
  pattern <- sprintf("^\\s*(%s)\\s*=", paste(vars, collapse = "|"))
  any(grepl(pattern, lines, ignore.case = TRUE))
}

# The lines of an .Renviron that define one of `vars`, for showing the user
# what to delete by hand. The package never deletes them itself, and never
# shows the value of a token line: the sitrep promises that no token reaches
# its output, and a line copied from the file verbatim was the one place
# where one did. The user needs the name to find the line, not the value.
renviron_lines_for <- function(lines, vars) {
  if (length(lines) == 0) {
    return(character())
  }
  pattern <- sprintf("^\\s*(%s)\\s*=", paste(vars, collapse = "|"))
  lines <- trimws(lines[grepl(pattern, lines, ignore.case = TRUE)])
  secret <- grepl("^[^=]*TOKEN[^=]*=", lines, ignore.case = TRUE)
  lines[secret] <- sub(
    "^([^=[:space:]]+)[[:space:]]*=.*$", "\\1=<value hidden>",
    lines[secret]
  )
  # A host line may carry a username or password in its URL.
  host_lines <- which(!secret)
  for (i in host_lines) {
    parts <- regmatches(lines[[i]], regexec("^([^=]*=)(.*)$", lines[[i]]))[[1]]
    if (length(parts) == 3) {
      lines[[i]] <- paste0(parts[[2]], strip_userinfo(parts[[3]]))
    }
  }
  lines
}

# The .Renviron files, user then project, that define one of `vars`; for
# telling a user which file to edit by hand.
renviron_files_defining <- function(vars) {
  files <- unique(c(renviron_path("user"), renviron_path("project")))
  files[purrr::map_lgl(files, function(path) {
    renviron_has_vars(read_renviron(path), vars)
  })]
}

renviron_path <- function(scope) {
  if (scope == "project") {
    return(file.path(startup_dir(), ".Renviron"))
  }
  user_file <- Sys.getenv("R_ENVIRON_USER", unset = "")
  if (nzchar(user_file)) {
    return(path.expand(user_file))
  }
  path.expand("~/.Renviron")
}

# --- the directory R started in --------------------------------------------------
#
# R reads the project .Renviron once, from the directory it was started in.
# getwd() at the time of a call is that directory only until the first
# setwd() (devtools::test(), a script that moves into a project, knitr), so
# the lookup uses the directory captured when the package was loaded.
#
# That capture is right when the package is loaded before anything moves the
# working directory, which is the usual case: library(jatosr) near the top of
# a session or a script. It is wrong when setwd() ran first. The shell that
# started R leaves the directory in the environment variable PWD, which
# setwd() does not touch, and measured under Rscript and `R` (macOS, R 4.6.1)
# R's own launcher resets PWD to the true starting directory even when the
# caller passed a wrong or stale one. But PWD is not a witness everywhere:
# Windows does not set it, and a front end that starts R in a directory
# without updating its own PWD (not measured here) leaves a stale one.
#
# So the two are weighed, not preferred: when they name the same directory
# there is nothing to decide; when they differ, the one whose .Renviron
# exists wins, and when both or neither have one the load-time directory
# stays. A project whose .Renviron sits in a directory R was not started in
# is therefore not reported, and one loaded after setwd() into another
# project with its own .Renviron is reported from the load-time directory:
# the sitrep names the file, and the user knows which one R read.
detect_startup_dir <- function(cwd = NULL, pwd = Sys.getenv("PWD", unset = NA_character_)) {
  cwd <- cwd %||% getwd()
  if (!rlang::is_string(pwd) || !nzchar(pwd) || !dir.exists(pwd)) {
    return(cwd)
  }
  same <- identical(
    normalizePath(pwd, mustWork = FALSE),
    normalizePath(cwd, mustWork = FALSE)
  )
  if (same) {
    return(cwd)
  }
  has_file <- function(dir) file.exists(file.path(dir, ".Renviron"))
  if (has_file(pwd) && !has_file(cwd)) {
    return(pwd)
  }
  cwd
}

# Falls back to the working directory when the package was not loaded the
# usual way (the namespace was attached by a tool that skips .onLoad()).
startup_dir <- function() {
  the$startup_dir %||% getwd()
}
