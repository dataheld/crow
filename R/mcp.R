# tier I: testServer ====

module_test_server <- function(
  path,
  server = "NULL",
  server_args = "list()",
  expr = "NULL",
  reactlog = FALSE
) {
  log <- withr::local_tempfile(fileext = ".log")
  sections <- tryCatch(
    callr::r(
      child_call,
      args = list(
        "test_server_sections",
        list(server, server_args, expr, reactlog),
        path
      ),
      wd = path,
      stdout = log,
      stderr = "2>&1",
      timeout = 120
    ),
    error = \(cnd) list(Error = conditionMessage(cnd))
  )
  agent_report(sections, log = readLines(log))
}

#' Runs in the R process at the package root.
#' @noRd
test_server_sections <- function(server, server_args, expr, reactlog) {
  env <- new.env(parent = asNamespace(pkgload::pkg_name()))
  server <- eval(rlang::parse_expr(server), env)
  server_args <- eval(rlang::parse_expr(server_args), env)
  expr <- rlang::parse_expr(paste0("{\n", expr, "\n}"))
  withr::local_options(shiny.reactlog = reactlog)
  report <- new.env()
  report$sections <- list()
  report$conditions <- character()
  record <- function(value, env) {
    session <- get("session", envir = env)
    report$sections[["Value of `expr`"]] <- print_text(value)
    report$sections <- c(report$sections, testbed_sections(session$userData))
    if (reactlog) {
      report$sections[["Reactlog events"]] <- reactlog_lines(
        session_reactlog(shiny::reactlog(), session$token)
      )
    }
  }
  tryCatch(
    withCallingHandlers(
      rlang::inject(shiny::testServer(
        module2app_bare_server(server, server_args),
        record(!!expr, environment())
      )),
      message = \(cnd) {
        report$conditions <- c(report$conditions, conditionMessage(cnd))
        invokeRestart("muffleMessage")
      },
      warning = \(cnd) {
        report$conditions <- c(report$conditions, conditionMessage(cnd))
        invokeRestart("muffleWarning")
      }
    ),
    error = \(cnd) {
      report$sections[["Error"]] <- conditionMessage(cnd)
    }
  )
  c(report$sections, list(`Messages and warnings` = report$conditions))
}

testbed_sections <- function(user_data) {
  testbed <- user_data$crow_testbed
  tree_sections(
    server_args = tree_text(testbed$server_args, testbed$effective_args),
    returns = tree_text(testbed$res)
  )
}

tree_sections <- function(server_args, returns) {
  list(
    `Server arguments (unevaluated)` = server_args$unevaluated,
    `Server arguments (evaluated)` = server_args$evaluated,
    `Return value (unevaluated)` = returns$unevaluated,
    `Return value (evaluated)` = returns$evaluated
  )
}

#' Calls a crow function in a child R process.
#' Looks it up only after loading the package at `path`,
#' so that developing crow itself runs its working tree.
#' @noRd
child_call <- function(fun, args, path = NULL) {
  if (!is.null(path)) {
    # jarl-ignore undesirable_function: later calls run at the package root.
    setwd(path)
    pkgload::load_all(quiet = TRUE)
  }
  do.call(utils::getFromNamespace(fun, "crow"), args, quote = TRUE)
}

reactlog_lines <- function(events) {
  purrr::map_chr(
    events,
    \(event) jsonlite::toJSON(event, auto_unbox = TRUE, null = "null")
  )
}

# report ====

#' Formats sections as markdown for agents,
#' with errors and warnings first.
#' @noRd
agent_report <- function(sections, log = character()) {
  sections[["Log"]] <- c(sections[["Log"]], log)
  sections <- c(
    sections["Error"],
    list(`Errors and warnings in the log` = log_problems(sections[["Log"]])),
    sections[setdiff(names(sections), "Error")]
  )
  sections <- purrr::compact(sections)
  sections <- sections[lengths(sections) > 0]
  if (length(sections) == 0) {
    return("Nothing to report.")
  }
  paste0(
    "## ",
    names(sections),
    "\n",
    purrr::map_chr(sections, \(x) paste(x, collapse = "\n")),
    collapse = "\n\n"
  )
}

#' Lines mentioning errors or warnings,
#' with the lines of their condition messages which follow,
#' such as the `!` and `i` bullets of rlang.
#' @noRd
log_problems <- function(lines) {
  text <- sub("^\\[[^]]*\\] ", "", lines)
  problem <- grepl("error|warning", text, ignore.case = TRUE)
  continues <- grepl(
    "^(!|\u2139|\u2716|\u2022|\\s|Caused by|Backtrace|[0-9]+\\. )",
    text
  )
  for (i in seq_along(lines)[-1]) {
    problem[i] <- problem[i] || (problem[i - 1] && continues[i])
  }
  lines[problem]
}
