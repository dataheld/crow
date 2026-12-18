# run modules for agents ====

#' Run a module for coding agents
#'
#' Runs a shiny module of the package at `path` in a new R process,
#' and reports what it does,
#' as markdown for coding agents.
#' The module runs in [module2app_bare()],
#' the testbed without displays for humans.
#'
#' Agents call these functions from their shell in the package root,
#' such as `Rscript -e 'crow::module_test_server(foo_server)'`,
#' so the module runs with that shell's R, library and environment.
#' The new R process starts in `path`,
#' runs the `.Rprofile` there,
#' and loads the package with [pkgload::load_all()],
#' so it runs the working tree, not an installed version.
#'
#' Use the lightest function that answers the question:
#' - `module_test_server()` runs [shiny::testServer()]
#'   on [module2app_bare_server()],
#'   without a browser.
#'   It takes a few seconds,
#'   and answers questions about server logic,
#'   reactive arguments and return values.
#' - `module_test_app()` runs [module2app_bare()] in Chrome,
#'   through [local_app_driver()],
#'   sets its inputs,
#'   screenshots the module UI and stops.
#'   It takes about ten seconds,
#'   and answers questions about rendered HTML, JavaScript and layout.
#'
#' Both report
#' the server arguments and return values
#' as unevaluated and evaluated trees (see [mixed_react_tree()]),
#' the raw events of [shiny::reactlog()] on request,
#' and the logs,
#' errors first.
#' Read the errors in the logs, too:
#' a module can fail there without failing the function.
#'
#' The arguments `module_ui`, `module_server`, `expr`,
#' `ui_args`, `server_args` and `ui_wrapper` are R code,
#' which the function [defuses][rlang::topic-defuse]
#' and evaluates in the new R process,
#' in the namespace of the package.
#' Inject values from the calling process with `!!`.
#'
#' @param module_ui,module_server
#' Module functions, such as `counter_button_ui` and `counter_button_server`.
#' @param expr
#' Code run inside [shiny::testServer()],
#' with `session`, `input` and `output`.
#' The module has the ID `test_object`,
#' so set its inputs with ``session$setInputs(`test_object-button` = 1)``,
#' read its outputs as ``output$`test_object-out` ``,
#' and change reactive server arguments with
#' `session$setInputs(crow_server_args = list(increment_by = 5))`
#' (see [module2app_bare()]).
#' @param ui_args,server_args
#' Named lists of arguments to `module_ui` and `module_server`.
#' Only the reactives in `server_args` can change.
#' @param ui_wrapper
#' A function to wrap the module UI in a page,
#' such as `bslib::page_fluid`.
#' @param inputs
#' A list of sets of inputs to the app, set in this order.
#' Each set is a named list of input values,
#' which [`shinytest2::AppDriver`]'s `$set_inputs()` sets
#' before it waits for the app to be idle.
#' Name inputs as in `expr`, such as `` `test_object-button` ``,
#' and click action buttons with the value `"click"`.
#' To change reactive server arguments,
#' give `crow_server_args` in a set of its own.
#' @param screenshot
#' The path of a PNG file to write a screenshot of the module UI to,
#' after the app has received all `inputs`,
#' or `NULL` for no screenshot.
#' @param reactlog
#' Whether to report the raw events of [shiny::reactlog()],
#' one JSON object per line,
#' to inspect which reactives depend on which.
#' The testbed's own reactives are labelled `crow_*`.
#' @param path
#' The root of the R package, which contains `DESCRIPTION`.
#' @return
#' The report, as markdown text,
#' of class `crow_report`, which prints as is.
#' @examples
#' \dontrun{
#' module_test_server(
#'   counter_button_server,
#'   {
#'     session$setInputs(`test_object-button` = 1)
#'     output$`test_object-out`
#'   },
#'   server_args = list(increment_by = shiny::reactiveVal(2L))
#' )
#' module_test_app(
#'   counter_button_ui,
#'   counter_button_server,
#'   inputs = list(
#'     list(`test_object-button` = "click"),
#'     list(crow_server_args = list(increment_by = 5)),
#'     list(`test_object-button` = "click")
#'   ),
#'   server_args = list(increment_by = shiny::reactiveVal(1L)),
#'   screenshot = "counter_button.png"
#' )
#' }
#' @family agentic coding
#' @export
module_test_server <- function(
  module_server = NULL,
  expr = NULL,
  server_args = list(),
  reactlog = FALSE,
  path = "."
) {
  checkmate::assert_flag(reactlog)
  run_child(
    path,
    "test_server_sections",
    list(
      rlang::enexpr(module_server),
      rlang::enexpr(expr),
      rlang::enexpr(server_args),
      reactlog
    )
  )
}

#' @rdname module_test_server
#' @export
module_test_app <- function(
  module_ui = NULL,
  module_server = NULL,
  inputs = list(),
  ui_args = list(),
  server_args = list(),
  ui_wrapper = shiny::basicPage,
  screenshot = NULL,
  reactlog = FALSE,
  path = "."
) {
  checkmate::assert_list(inputs, types = "list")
  checkmate::assert_flag(reactlog)
  if (!is.null(screenshot)) {
    checkmate::assert_path_for_output(
      screenshot,
      overwrite = TRUE,
      extension = "png"
    )
    screenshot <- fs::path_abs(screenshot)
  }
  app <- rlang::call2(
    rlang::expr(crow::module2app_bare),
    module_ui = rlang::enexpr(module_ui),
    module_server = rlang::enexpr(module_server),
    ui_args = rlang::enexpr(ui_args),
    server_args = rlang::enexpr(server_args),
    ui_wrapper = rlang::enexpr(ui_wrapper)
  )
  run_child(
    path,
    "test_app_sections",
    list(app, inputs, screenshot, reactlog)
  )
}

#' callr runs the `.Rprofile` of the parent's working directory,
#' not that of the child's `wd`.
#' @noRd
run_child <- function(path, fun, args) {
  checkmate::assert_directory_exists(path)
  log <- withr::local_tempfile(fileext = ".log")
  sections <- tryCatch(
    withr::with_dir(
      path,
      callr::r(
        child_call,
        list(fun, args),
        stdout = log,
        stderr = "2>&1",
        timeout = 120
      )
    ),
    error = \(cnd) list(Error = conditionMessage(cnd$parent %||% cnd))
  )
  agent_report(sections, log = read_log(log))
}

#' Looks the crow function up only after loading the package,
#' so that developing crow itself runs its working tree.
#' @noRd
child_call <- function(fun, args) {
  pkgload::load_all(quiet = TRUE)
  do.call(utils::getFromNamespace(fun, "crow"), args, quote = TRUE)
}

read_log <- function(path) {
  if (file.exists(path)) readLines(path, warn = FALSE) else character()
}

#' Runs in the R process at the package root.
#' @noRd
test_server_sections <- function(module_server, expr, server_args, reactlog) {
  env <- new.env(parent = asNamespace(pkgload::pkg_name()))
  module_server <- eval(module_server, env)
  server_args <- eval(server_args, env)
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
        module2app_bare_server(module_server, server_args),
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

#' Runs in the R process at the package root.
#' @noRd
test_app_sections <- function(app, inputs, screenshot, reactlog) {
  factory <- rlang::new_function(NULL, app, asNamespace(pkgload::pkg_name()))
  # Below the timeout of run_child(), so shinytest2 reports why a start failed.
  driver <- local_app_driver(
    factory,
    load_timeout = 90 * 1000,
    options = list(shiny.reactlog = TRUE)
  )
  sections <- tryCatch(
    {
      purrr::walk(inputs, \(set) set_app_inputs(driver, set))
      list(Screenshot = take_screenshot(driver, screenshot))
    },
    error = \(cnd) list(Error = conditionMessage(cnd))
  )
  c(sections, app_sections(driver, reactlog))
}

set_app_inputs <- function(driver, inputs) {
  rlang::exec(
    driver$set_inputs,
    !!!inputs,
    allow_no_input_binding_ = identical(names(inputs), "crow_server_args"),
    wait_ = FALSE
  )
  driver$wait_for_idle()
}

#' chromote reports a failed screenshot only as a warning,
#' after which shinytest2 fails to copy the missing file.
#' @noRd
take_screenshot <- function(driver, file) {
  if (is.null(file)) {
    return(NULL)
  }
  withCallingHandlers(
    driver$get_screenshot(file),
    warning = \(cnd) rlang::abort(conditionMessage(cnd), call = NULL)
  )
  file
}

app_sections <- function(driver, reactlog) {
  outputs <- driver$get_values(input = FALSE, output = TRUE, export = FALSE)
  outputs <- outputs$output[startsWith(names(outputs$output), "test_object-")]
  sections <- c(
    tree_sections(
      server_args = driver$get_value(export = "server_args"),
      returns = driver$get_value(export = "returns")
    ),
    list(
      `Module outputs` = paste0(
        "output$`",
        names(outputs),
        "`: ",
        purrr::map_chr(outputs, print_text),
        recycle0 = TRUE
      )
    )
  )
  if (reactlog) {
    sections[["Reactlog events"]] <- reactlog_lines(
      driver$get_value(export = "reactlog")
    )
  }
  c(sections, list(Log = log_lines(driver)))
}

log_lines <- function(driver) {
  logs <- as.data.frame(driver$get_logs())
  logs <- logs[logs$level != "websocket", ]
  paste0("[", logs$location, " ", logs$level, "] ", logs$message)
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
  text <- if (length(sections) == 0) {
    "Nothing to report."
  } else {
    paste0(
      "## ",
      names(sections),
      "\n",
      purrr::map_chr(sections, \(x) paste(x, collapse = "\n")),
      collapse = "\n\n"
    )
  }
  structure(text, class = "crow_report")
}

#' @export
print.crow_report <- function(x, ...) {
  writeLines(x)
  invisible(x)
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
