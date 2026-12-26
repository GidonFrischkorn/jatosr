#' Forget what this session remembers about a profile
#'
#' A token read from the credential store is kept in memory for the rest of
#' the session, so that [jatos_connection()], which most functions call by
#' default, does not ask the store on every request. When a token is replaced
#' somewhere this package does not see (in the own application of the keychain,
#' say, or by another R session), the old one keeps being sent until it is
#' forgotten. This function drops what the session remembers, so that the
#' next connection reads the credential store again, and a rotated token
#' needs no restart of R.
#'
#' It forgets, for the profile (or for every profile with `all = TRUE`):
#' * the token read from the credential store or typed at a prompt, for every
#'   host it was used with;
#' * what [jatos_token_info()] learned about that token's expiry, and the
#'   record that [jatos_connection()] already warned about it, so a renewed
#'   token is checked and warned about afresh;
#' * the record that a warning about sending the profile's token to a host
#'   other than its own was already shown.
#'
#' It touches neither the credential store, nor the profile configuration
#' file, nor any environment variable: nothing is deleted from the machine
#' (see [jatos_remove_credentials()] for that), and an environment variable
#' that defines the token still wins. A connection made with an explicit
#' `token =` keeps that token. A connection that took its token from the
#' credential store fetches it from there again at its next request; one
#' whose token was typed at a prompt cannot, and its next request fails with
#' class `jatosr_no_token` until [jatos_connection()] is called again.
#'
#' To replace a token, store the new one with [jatos_set_credentials()],
#' which also forgets the old one. Use this function when the new token was
#' stored by other means.
#'
#' @param profile Name of the credential profile. `"default"` unless
#'   `JATOS_PROFILE` is set. Case-insensitive; see [jatos_list_profiles()].
#' @param all If `TRUE`, forget every profile of this session. `profile` must
#'   not be given then.
#'
#' @return The names of the profiles that held something to forget, as a
#'   character vector, invisibly; `character(0)` when there was nothing.
#' @seealso [jatos_set_credentials()], [jatos_remove_credentials()],
#'   `vignette("credentials")`.
#' @export
#' @examples
#' # Only this session's memory is touched; the credential store is not read.
#' jatos_forget_credentials(all = TRUE)
jatos_forget_credentials <- function(profile = Sys.getenv("JATOS_PROFILE", "default"),
                                     all = FALSE) {
  check_flag(all)
  if (all) {
    if (!missing(profile)) {
      cli::cli_abort(
        "Give either {.arg profile} or {.code all = TRUE}, not both.",
        class = "jatosr_bad_argument"
      )
    }
    profiles <- session_state_profiles()
  } else {
    profiles <- check_profile(profile)
  }

  forgot <- lapply(profiles, forget_profile_state)
  names(forgot) <- profiles
  forgot <- Filter(function(x) length(x) > 0, forgot)

  if (length(forgot) == 0) {
    target <- if (all) "any profile" else paste0("profile ", profiles)
    cli::cli_inform(c("i" = "Nothing to forget for {target}: this session holds no token or warning state for it."))
    return(invisible(character()))
  }
  for (name in names(forgot)) {
    what <- forgot[[name]]
    cli::cli_inform(c(
      "v" = "Forgot {what} of profile {.val {name}}."
    ))
  }
  cli::cli_inform(c(
    "i" = "The credential store, the profile configuration and the environment variables are unchanged; the next connection reads the token again."
  ))
  invisible(names(forgot))
}

# The profiles this session holds any state for.
session_state_profiles <- function() {
  from_expiry <- vapply(the$token_expiry, function(x) x$profile %||% NA_character_, character(1))
  from_warned <- sub(" .*$", "", the$host_warned)
  profiles <- c(names(the$token_cache), from_expiry, from_warned)
  sort(unique(profiles[!is.na(profiles)]))
}

# Drops one profile's session state and says which kinds it held. The other
# once-per-session records (an unusual-looking token, an environment token
# shadowing the store, a newer configuration file) are about the machine or
# the token's shape, not about what the session has cached, and stay.
forget_profile_state <- function(profile) {
  profile <- tolower(profile)
  what <- character()

  if (!is.null(the$token_cache[[profile]])) {
    n <- length(the$token_cache[[profile]])
    what <- c(what, if (n == 1) "the cached token" else paste0("the cached tokens (", n, " hosts)"))
    token_cache_clear(profile)
  }

  owned <- vapply(the$token_expiry, function(x) identical(x$profile, profile), logical(1))
  keys <- as.character(names(the$token_expiry)[owned])
  if (length(keys) > 0) {
    what <- c(what, "the remembered token expiry")
    the$token_expiry[keys] <- NULL
    the$expiry_warned <- setdiff(the$expiry_warned, keys)
  }

  warned <- startsWith(the$host_warned, paste0(profile, " "))
  if (any(warned)) {
    what <- c(what, "the host warning memory")
    the$host_warned <- the$host_warned[!warned]
  }
  what
}
