#' Connect to a JATOS server
#'
#' Builds the connection object that every API function takes as its `conn`
#' argument. With no arguments, the host and token of the active credential
#' profile are looked up: the host from `JATOS_HOST` (or
#' `JATOS_HOST_<PROFILE>`) or the profile configuration file, the token from
#' `JATOS_TOKEN` (or `JATOS_TOKEN_<PROFILE>`) or the system credential store
#' (see [jatos_set_credentials()] and [jatos_credentials_sitrep()]). A named
#' profile is how you keep tokens for several accounts on one server, or for
#' several servers, side by side. Explicit `host` and `token` arguments take
#' precedence over both.
#'
#' Everything is resolved here rather than at the first request, so a missing
#' or unreadable token is an error where the connection is built, and a
#' credential store that has to be unlocked asks once. When
#' [jatos_token_info()] has seen that the token expires within seven days,
#' the next `jatos_connection()` warns once per session.
#'
#' @section The connection holds no token:
#' `conn` carries the profile name, the host and an opaque session id — not
#' the secret. The token itself stays in this R session, in an environment
#' the package owns, and is fetched only inside the request builder. So
#' `saveRDS(conn)`, `save.image()`, an `.RData` written at the end of a
#' session, a knitr cache or a targets store may hold a connection without
#' writing a token to disk. A connection read back in another session has a
#' dead id and resolves its profile afresh, so it keeps working if that
#' profile is still stored.
#'
#' This is a guarantee about this package's own objects. A token you assign
#' to a variable yourself, or pass as `token =` and keep, is an ordinary
#' string and is saved like one.
#'
#' @param profile Name of the credential profile, as given to
#'   [jatos_set_credentials()]. Defaults to the `JATOS_PROFILE` environment
#'   variable, or `"default"` when that is unset, so a single-account setup
#'   never passes it. Case-insensitive.
#' @param host Base URL of the JATOS server, e.g. `"https://jatos.example.org"`.
#'   Defaults to the profile's host.
#' @param token Personal access token. Defaults to the profile's stored
#'   token. Kept for this connection and for this session only.
#'
#' @return An object of class `jatos_connection` with elements `profile`,
#'   `host`, `api_url`, `id`, `auth_from` and `user_agent`. There is no
#'   `token` element.
#' @export
#' @examples
#' \dontrun{
#' # needs a JATOS server and a stored API token
#' conn <- jatos_connection()
#' conn
#' admin <- jatos_connection("lab_admin")
#' jatos_studies(conn = admin)
#' }
jatos_connection <- function(profile = Sys.getenv("JATOS_PROFILE", "default"),
                             host = NULL,
                             token = NULL) {
  profile <- check_profile(profile)
  explicit_host <- !is.null(host)
  host <- normalise_host(jatos_host(profile, host))
  # Resolved here rather than at the first request, so that a missing token
  # is an error where the connection is built, the unlock prompt of a
  # credential store happens once and at a predictable moment, and the two
  # warnings below have something to look at.
  resolved <- resolve_token(profile, token, host = host)
  warn_if_unusual_token(reveal_secret(resolved$secret), once = TRUE)
  warn_host_mismatch(
    profile, host, resolved$source,
    origin = if (explicit_host) "argument" else "env"
  )
  conn <- new_connection(
    host = host,
    profile = profile,
    token = if (identical(resolved$source, "argument")) reveal_secret(resolved$secret),
    auth_from = resolved$source
  )
  warn_expiring_token(conn)
  conn
}

# No RNG: drawing from the random stream inside a constructor would move a
# user's seed and make an analysis that builds a connection irreproducible.
new_connection_id <- function() {
  the$conn_counter <- the$conn_counter + 1L
  sprintf("cn_%d_%d", Sys.getpid(), the$conn_counter)
}

# The connection carries `id`, not the token. An explicit `token =` argument
# belongs to this one connection rather than to the profile, so it goes in a
# session-only store under that id; everything else is resolved from the
# profile when a request needs it. What a serialised connection holds is the
# id, which means nothing in any other session.
new_connection <- function(host,
                           profile = "default",
                           token = NULL,
                           auth_from = "keyring",
                           class = "jatos_connection") {
  id <- new_connection_id()
  if (!is.null(token)) {
    the$conn_tokens[[id]] <- new_secret(token)
  }
  structure(
    list(
      profile = profile,
      host = host,
      api_url = paste0(host, "/jatos/api/v1"),
      id = id,
      auth_from = auth_from,
      user_agent = jatos_user_agent()
    ),
    class = class
  )
}

# A token that came from the credential store (or was typed once for the
# profile) is about to be sent to a host other than the one recorded for the
# profile in profiles.json. That is right for a mirror or a renamed server
# and a leak for anything else, so it is said, once per profile and host in
# a session. The host can differ because an explicit `host` says so, or
# because `JATOS_HOST` names another server than the profile does; the store
# holds no host, so profiles.json is the only thing to compare with. Nothing
# to compare against when the profile has no recorded host. An environment
# token is the CI path and sent wherever its own variables say, which stays
# free, unless an explicit `host` overrides what they say.
#
# `origin` says where the host came from, for the wording: "argument" (an
# explicit `host =`), "env" (the environment variable) or "connection" (an
# existing connection object whose token is resolved again at request time).
warn_host_mismatch <- function(profile, host, source,
                               origin = c("env", "argument", "connection"),
                               call = rlang::caller_env()) {
  origin <- rlang::arg_match(origin)
  from_store <- source %in% c("keyring", "prompt")
  if (!from_store && !(identical(origin, "argument") && identical(source, "env"))) {
    return(invisible(NULL))
  }
  recorded <- if (from_store) stored_host(profile) else configured_host(profile)
  if (is.na(recorded) || identical(recorded, host)) {
    return(invisible(NULL))
  }
  key <- paste(profile, host)
  if (key %in% the$host_warned) {
    return(invisible(NULL))
  }
  the$host_warned <- c(the$host_warned, key)
  lead <- switch(origin,
    argument = "{.arg host} {.url {host}} is not the host of profile {.val {profile}}, which is {.url {recorded}}.",
    connection = "This connection's host {.url {host}} is not the host of profile {.val {profile}}, which is {.url {recorded}}.",
    "{.envvar {credential_var('HOST', profile)}} names {.url {host}}, which is not the host of profile {.val {profile}}: that is {.url {recorded}}."
  )
  cli::cli_warn(
    c(
      lead,
      "i" = "The profile's token will be sent to {.url {host}}. If that server is a different one, pass its {.arg token} as well, or store it as a profile of its own with {.fn jatos_set_credentials}."
    ),
    call = call
  )
  invisible(NULL)
}

# The host recorded for the profile in profiles.json, as jatos_connection()
# would normalise it, or NA when there is none or it is not a URL. The
# environment is deliberately not consulted: it is what is being compared.
stored_host <- function(profile) {
  raw <- config_host(profile)
  if (is.null(raw)) {
    return(NA_character_)
  }
  tryCatch(
    suppressWarnings(normalise_host(raw)),
    error = function(cnd) NA_character_
  )
}

# The profile's host as jatos_connection() would normalise it, or NA when
# none is configured or the configured value is not a URL.
configured_host <- function(profile) {
  raw <- jatos_host(profile, missing = "na")
  if (is.na(raw)) {
    return(NA_character_)
  }
  tryCatch(
    suppressWarnings(normalise_host(raw)),
    error = function(cnd) NA_character_
  )
}

jatos_user_agent <- function() {
  paste0("jatosr/", utils::packageVersion("jatosr"))
}

normalise_host <- function(host, call = rlang::caller_env()) {
  check_string(host, arg = "host", call = call)
  host <- trimws(host)
  host <- sub("/+$", "", host)
  host <- sub("/jatos/api/v1(/.*)?$", "", host)
  host <- sub("/+$", "", host)
  if (!grepl("^https?://[^/]+", host)) {
    # a value that is not a URL may still be user:password@host
    shown <- strip_userinfo(host)
    cli::cli_abort(
      "{.arg host} must be a URL starting with {.code https://}, got {.val {shown}}.",
      call = call,
      class = "jatosr_bad_argument"
    )
  }
  parts <- parse_host(host)
  if (!is.na(parts$userinfo)) {
    # never echoed: the part before the @ may be a password
    shown <- strip_userinfo(host)
    cli::cli_abort(
      c(
        "{.arg host} must not contain a username or password.",
        "x" = "Found one before the {.code @} in the host; it is not shown here.",
        "i" = "Use {.url {shown}} and give the token to {.fn jatos_set_credentials}."
      ),
      call = call,
      class = "jatosr_bad_argument"
    )
  }
  # A host curl would read differently from how it is spelled (a "/", "?" or
  # "#" inside what looks like userinfo) is refused without being shown: what
  # stands before the "@" may be a password.
  parsed <- tryCatch(httr2::url_parse(host), error = function(cnd) NULL)
  if (is.null(parsed) || !nzchar(parsed$hostname %||% "")) {
    cli::cli_abort(
      c(
        "{.arg host} is not a valid URL.",
        "i" = "It is not shown here, in case it contains a username or password."
      ),
      call = call,
      class = "jatosr_bad_argument"
    )
  }
  if (identical(parts$scheme, "http") && !parts$hostname %in% c("localhost", "127.0.0.1", "::1")) {
    cli::cli_warn(
      c(
        "{.arg host} uses plain {.code http://}; the token will travel unencrypted.",
        "i" = "Use {.code https://} unless the server is on your own machine."
      ),
      call = call
    )
  }
  host
}

# The parts of a URL that decide where a request goes: scheme, userinfo (NA
# when there is none), lower-cased hostname without brackets, port (NA when
# there is none). Only the authority is parsed, so an @ in the path is not
# userinfo. NULL for something that is not an http(s) URL.
parse_host <- function(host) {
  m <- regmatches(host, regexec("^(https?)://([^/?#]*)", host))[[1]]
  if (length(m) == 0) {
    return(NULL)
  }
  authority <- m[[3]]
  at <- regexpr("@[^@]*$", authority)
  userinfo <- if (at > 0) substr(authority, 1, at - 1) else NA_character_
  hostport <- if (at > 0) substring(authority, at + 1) else authority
  if (startsWith(hostport, "[")) {
    hostname <- sub("^\\[([^]]*)\\].*$", "\\1", hostport)
    port <- sub("^\\[[^]]*\\]:?", "", hostport)
  } else {
    hostname <- sub(":.*$", "", hostport)
    port <- if (grepl(":", hostport, fixed = TRUE)) sub("^[^:]*:", "", hostport) else ""
  }
  list(
    scheme = m[[2]],
    userinfo = userinfo,
    hostname = tolower(hostname),
    port = if (nzchar(port)) port else NA_character_
  )
}

# What may be shown of a host that may carry a username or password. For
# display only, and it errs towards hiding: everything between the scheme (any
# scheme, any case, even a mistyped one) and the last "@" is dropped, a
# leading quote included in what is kept, so that a password containing "/",
# "?" or "#" goes too. `user:pw@host` without a scheme is covered by the same
# pattern. Vectorised and NA-safe, because the listings pass whole columns
# through it.
strip_userinfo <- function(host) {
  sub("^[[:space:]]*([\"']?([A-Za-z][A-Za-z0-9+.-]*:/*)?).*@", "\\1", host)
}

is_jatos_connection <- function(x) {
  inherits(x, "jatos_connection")
}

check_connection <- function(conn, call = rlang::caller_env()) {
  if (!is_jatos_connection(conn)) {
    cli::cli_abort(
      "{.arg conn} must be a {.cls jatos_connection}, created with {.fn jatos_connection}.",
      call = call,
      class = "jatosr_bad_argument"
    )
  }
  invisible(conn)
}

#' @export
format.jatos_connection <- function(x, ...) {
  c(
    "<jatos_connection>",
    paste0("  profile: ", x$profile),
    paste0("  host:    ", x$host),
    paste0("  api:     ", x$api_url),
    paste0("  token:   ", token_source_label(x))
  )
}

# There is no token to print any more, so the line says where the one this
# connection will use comes from. That is the question a user printing a
# connection is actually asking.
token_source_label <- function(x) {
  switch(x$auth_from,
    argument = "supplied as an argument",
    env = paste0("from ", credential_var("TOKEN", x$profile)),
    keyring = "from the credential store",
    prompt = "entered in this session",
    "not resolved"
  )
}

#' @export
print.jatos_connection <- function(x, ...) {
  cat(format(x), sep = "\n")
  invisible(x)
}
