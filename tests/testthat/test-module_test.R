pkg_root <- function() {
  path <- testthat::test_path("..", "..")
  if (!file.exists(file.path(path, "DESCRIPTION"))) {
    testthat::skip("Needs the package source.")
  }
  normalizePath(path)
}

#' A package using crow, which is not installed.
#' Under R CMD check, shinytest2 would not load it from its source.
local_module_pkg <- function(label = "Count", .local_envir = parent.frame()) {
  if (!"crow" %in% rownames(utils::installed.packages())) {
    testthat::skip("Needs crow installed, as packages using crow do.")
  }
  withr::local_envvar(TESTTHAT_IS_CHECKING = NA, .local_envir = .local_envir)
  path <- withr::local_tempdir(.local_envir = .local_envir)
  writeLines(
    c("Package: modpkg", "Version: 0.0.1", "Imports: crow, shiny"),
    file.path(path, "DESCRIPTION")
  )
  dir.create(file.path(path, "R"))
  write_module(path, label)
  path
}

write_module <- function(path, label) {
  writeLines(
    c(
      "mod_server <- function(id) {",
      "  shiny::moduleServer(id, function(input, output, session) {",
      sprintf("    shiny::reactive('%s')", label),
      "  })",
      "}"
    ),
    file.path(path, "R", "mod.R")
  )
}

#' A module package whose `.Rprofile` sets an option.
#' Its module `profile_server` returns that option
#' and an environment variable which no `.Rprofile` of the package sets.
local_profiled_pkg <- function(.local_envir = parent.frame()) {
  path <- local_module_pkg(.local_envir = .local_envir)
  writeLines(
    "options(modpkg.profile = 'package')",
    file.path(path, ".Rprofile")
  )
  writeLines(
    c(
      "profile_server <- function(id) {",
      "  shiny::moduleServer(id, function(input, output, session) {",
      "    c(getOption('modpkg.profile', ''), Sys.getenv('MODPKG_PROFILE'))",
      "  })",
      "}"
    ),
    file.path(path, "R", "profile.R")
  )
  path
}

test_that("module_test_server() reports trees, value and messages", {
  withr::local_dir(pkg_root())
  res <- module_test_server(
    counter_button_server,
    {
      session$setInputs(`test_object-button` = 1)
      message("hello from expr")
      output$`test_object-out`
    },
    server_args = list(increment_by = shiny::reactiveVal(2L))
  )
  expect_s3_class(res, "crow_report")
  expect_match(res, "## Value of `expr`\n[1] \"2\"", fixed = TRUE)
  expect_match(res, "## Return value (evaluated)\n[1] 2", fixed = TRUE)
  expect_match(res, "## Server arguments (evaluated)", fixed = TRUE)
  expect_match(res, "hello from expr", fixed = TRUE)
})

test_that("module_test_server() prints the report as markdown", {
  expect_output(
    print(agent_report(list(Error = "boom"))),
    "^## Error\nboom$"
  )
})

test_that("module_test_server() changes reactive server arguments", {
  res <- module_test_server(
    counter_button_server,
    {
      session$setInputs(crow_server_args = list(increment_by = 5))
      session$setInputs(`test_object-button` = 1)
    },
    server_args = list(increment_by = shiny::reactiveVal(1L)),
    path = pkg_root()
  )
  expect_match(res, "## Return value (evaluated)\n[1] 5", fixed = TRUE)
  expect_match(res, "$increment_by\n[1] 5", fixed = TRUE)
})

test_that("module_test_server() injects values from the calling process", {
  by <- 3L
  res <- module_test_server(
    counter_button_server,
    session$setInputs(`test_object-button` = 1),
    server_args = list(increment_by = shiny::reactiveVal(!!by)),
    path = pkg_root()
  )
  expect_match(res, "## Return value (evaluated)\n[1] 3", fixed = TRUE)
})

test_that("module_test_server() reports reactlog events on request", {
  res <- module_test_server(
    counter_button_server,
    session$setInputs(`test_object-button` = 1),
    reactlog = TRUE,
    path = pkg_root()
  )
  expect_match(res, "## Reactlog events\n{\"action\":", fixed = TRUE)
  expect_match(res, "input$test_object-button", fixed = TRUE)
  expect_no_match(
    module_test_server(counter_button_server, path = pkg_root()),
    "Reactlog",
    fixed = TRUE
  )
})

test_that("module_test_server() reports errors first", {
  expect_match(
    module_test_server(
      counter_button_server,
      stop("boom"),
      path = pkg_root()
    ),
    "^## Error\n.*boom"
  )
  expect_match(
    module_test_server(path = withr::local_tempdir()),
    "^## Error\n"
  )
})

test_that("module_test_server() runs the working tree of the package", {
  path <- local_module_pkg("before")
  run <- function() module_test_server(mod_server, path = path)
  expect_match(run(), "[1] \"before\"", fixed = TRUE)
  write_module(path, "after")
  expect_match(run(), "[1] \"after\"", fixed = TRUE)
})

test_that("module_test_server() runs the .Rprofile of the package", {
  path <- local_profiled_pkg()
  withr::local_dir(withr::local_tempdir())
  writeLines("Sys.setenv(MODPKG_PROFILE = 'caller')", ".Rprofile")
  expect_match(
    module_test_server(profile_server, path = path),
    '## Return value (evaluated)\n[1] "package" ""',
    fixed = TRUE
  )
})

test_that("module_test_app() sets inputs, reports and screenshots", {
  png <- withr::local_tempfile(fileext = ".png")
  res <- module_test_app(
    counter_button_ui,
    counter_button_server,
    inputs = list(
      list(crow_server_args = list(increment_by = 5)),
      list(`test_object-button` = "click")
    ),
    server_args = list(increment_by = shiny::reactiveVal(1L)),
    screenshot = png,
    reactlog = TRUE,
    path = pkg_root()
  )
  expect_s3_class(res, "crow_report")
  expect_no_match(res, "## Error", fixed = TRUE)
  expect_match(res, "## Return value (evaluated)\n[1] 5", fixed = TRUE)
  expect_match(res, "## Module outputs\noutput$`test_object-out`", fixed = TRUE)
  expect_match(res, "input$test_object-button", fixed = TRUE)
  expect_match(res, paste0("## Screenshot\n", png), fixed = TRUE)
  expect_true(file.exists(png))
})

test_that("module_test_app() reports errors of the app and the screenshot", {
  res <- module_test_app(
    function(id) NULL,
    counter_button_server,
    inputs = list(list(crow_server_args = list(nope = 1))),
    screenshot = withr::local_tempfile(fileext = ".png"),
    path = pkg_root()
  )
  expect_match(res, "^## Error\n[^#]*screenshot with 0 height")
  expect_match(
    res,
    "## Errors and warnings in the log\n[^#]*Cannot change server argument `nope`"
  )
})

test_that("module_test_app() does not take its start limit from the environment", {
  withr::local_envvar(SHINYTEST2_LOAD_TIMEOUT = "1")
  expect_no_match(
    module_test_app(
      counter_button_ui,
      counter_button_server,
      path = pkg_root()
    ),
    "## Error",
    fixed = TRUE
  )
})

test_that("module_test_app() runs the .Rprofile of the package", {
  path <- local_profiled_pkg()
  withr::local_dir(withr::local_tempdir())
  writeLines("Sys.setenv(MODPKG_PROFILE = 'caller')", ".Rprofile")
  expect_match(
    module_test_app(function(id) NULL, profile_server, path = path),
    '## Return value (evaluated)\n[1] "package" ""',
    fixed = TRUE
  )
})

test_that("log_problems() keeps whole condition messages", {
  lines <- c(
    "[shiny stderr] Listening on http://127.0.0.1:1234",
    "[shiny stderr] Error:",
    "[shiny stderr] ! Cannot change server argument `nope`",
    "[shiny stderr] \u2139 Only reactive arguments can change.",
    "[shiny stderr] Listening on http://127.0.0.1:1234"
  )
  expect_identical(log_problems(lines), lines[2:4])
})
