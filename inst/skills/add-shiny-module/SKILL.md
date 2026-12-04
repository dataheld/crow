---
name: add-shiny-module
description: Add a shiny module to an R package the crow way, with foo_ui, foo_server and a foo_app testbed from crow::module2app(), testServer() tests covering all server logic, and shinytest2 screenshots of the interaction inserted into the docs. Use when creating or restructuring a shiny module in an R package.
compatibility: Requires R, an R package with testthat 3e, and the R packages crow, shiny (1.6.0 or later), shinytest2 and pkgload. Screenshots need Chrome.
---

# Adding a shiny module

A module `foo` lives in `R/foo.R`, is tested in `tests/testthat/test-foo.R`,
and exports exactly these functions:

- `foo_ui(id, ...)`: the module UI.
- `foo_server(id, ...)`: the module server.
- `foo_app(...)`: the module in a [`crow::module2app()`](https://crow.maxheld.de/reference/module2app.html) testbed,
  to run and screenshot it alone.

Run all scripts and R from the package root.
`<skill>` is the directory of this file.

## 1. Set up the package once

In `DESCRIPTION`:

- Add `crow` and `shinytest2` to `Suggests`.
  crow is a development-time dependency;
  only `foo_app()` calls it,
  so the package works without crow.
  If `crow` is not on CRAN for this project,
  also add `dataheld/crow` to `Remotes`.
- Let roxygen2 use crow's tags:
  `Roxygen: list(markdown = TRUE, packages = "crow")`.
  Keep other `Roxygen` options.

## 2. Write the files

```sh
Rscript <skill>/scripts/new-module.R foo
```

This writes `R/foo.R` and `tests/testthat/test-foo.R`
from [`assets/`](assets/), and does not overwrite files.
The scaffold runs and passes its tests;
replace its placeholder logic with the real module.
Follow crow's own example modules,
[`counter_button`](https://github.com/dataheld/crow/blob/main/R/module2app.R)
and its nested parent `x_counter_button`.

### Server

- Wrap the logic in `shiny::moduleServer()`.
- For each argument, decide who provides its value
  ([Mastering Shiny, 19.3.3](https://mastering-shiny.org/scaling-modules.html#server-inputs)):
  - The R programmer who calls the module:
    a constant, fixed for the lifetime of the app,
    e.g. `set_to = 0L`.
  - The app user:
    a reactive, which changes as the user interacts with the app,
    e.g. `increment_by = shiny::reactiveVal(1L)`.
- Give an argument a default where a natural one exists,
  such as a starting value.
  Do not invent defaults for required inputs,
  such as the data the module shows.
  Instead, give `foo_app()` example `server_args`,
  so that `foo_app()` still runs without arguments.
- Assert the kind of each argument at the top of `foo_server()`,
  before `shiny::moduleServer()`:
  `stopifnot(shiny::is.reactive(x))` for a reactive,
  `stopifnot(!shiny::is.reactive(x))` for a constant.
  Write these assertions in the package itself:
  module code must not call crow,
  which stays in `Suggests`.
  Without the assertion,
  an argument of the wrong kind fails later with a cryptic error,
  e.g. `could not find function "data"`.
- Return a reactive, or a (nested) list of reactives,
  never a writable `shiny::reactiveVal()`:
  wrap it, e.g. `shiny::reactive(count())`.
  Return `NULL` only if the module has no output for its caller.
- Only read reactive arguments, even if they are writable.
  To give the caller a value, return it.
- Compose modules by calling the child's `bar_server(id = "bar", ...)`
  in the server and `bar_ui(ns("bar"))` in the UI.
- `input$x` is not a reactive.
  Wrap it to pass it to a module:
  `bar_server("bar", x = shiny::reactive(input$x))`.

### Reactive graph

Declare what each value is computed from,
and let shiny track the dependencies.
Do not subscribe to events to push values from one place to another.
[Mastering Shiny, chapters 13 to 16](https://mastering-shiny.org/reactive-motivation.html)
explain the reactive graph.

- Compute each value that derives from other values
  with `shiny::reactive()` or a render function.
  Do not compute it in an observer that writes it to a
  `shiny::reactiveVal()` or `shiny::reactiveValues()`
  ([16.4](https://mastering-shiny.org/reactivity-components.html#anti-patterns)).
  Such an observer runs also when no output needs the value,
  ends the session on an error instead of passing the error to the outputs,
  and hides the dependency from the graph.
- Use observers only for side effects outside the graph,
  such as `shiny::updateSelectInput()`, `shiny::showNotification()`,
  or writes to a file or database,
  and for state that no reactive expression can compute (see below).
  Create observers and outputs only at the top level of the module server,
  never inside an observer, a reactive or a render function
  ([15.3](https://mastering-shiny.org/reactivity-objects.html#observers-details)).
- Keep state in a `shiny::reactiveVal()`
  only if it does not derive from the current values of the inputs,
  such as a count that accumulates over clicks,
  or one value that several events set
  ([16.3](https://mastering-shiny.org/reactivity-components.html#case-studies)).
  Write it from as few observers as possible.
- To compute or act only when an event occurs, such as a click,
  bind the reactive, observer or render function to that event,
  e.g. `shiny::reactive(...) |> shiny::bindEvent(input$go)`.
  `shiny::bindEvent()` does what `shiny::eventReactive()`
  and `shiny::observeEvent()` do
  ([15.4.2](https://mastering-shiny.org/reactivity-objects.html#observeevent-and-eventreactive)),
  and also applies to render functions and works with `shiny::bindCache()`.
  Shiny recommends it since version 1.6.0.
- Read an input only where its value is used,
  such as in one branch of an `if`:
  a reactive depends on each value that it reads
  ([14.5](https://mastering-shiny.org/reactive-graph.html#dynamism)).
- Stop a computation that lacks a value with `shiny::req()`,
  or with `shiny::validate()` to tell the user why.
  The dependent outputs then stop and the session continues
  ([15.2.1](https://mastering-shiny.org/reactivity-objects.html#errors)).
- Use shiny's tools for time and cost, not timers in observers:
  `shiny::debounce()` or `shiny::throttle()` for inputs that change fast,
  `shiny::bindCache()` for expensive values,
  and `shiny::reactivePoll()` or `shiny::reactiveFileReader()` for data
  outside the app
  ([15.5](https://mastering-shiny.org/reactivity-objects.html#timed-invalidation-adv)).

Review the reactlog of the module (see below):
each observer that writes a reactive value must keep state
that no reactive expression can compute.

### UI

- Start with `ns <- shiny::NS(id)` and wrap every input and output ID in `ns()`.
- Return a `shiny::tagList()` of plain shiny tags.
  Do not add page functions or themes:
  the caller (or `module2app(ui_wrapper = )`) owns them.
- Only plain, non-reactive arguments.

### App

`foo_app(...)` passes `...` to `crow::module2app()`,
so callers can set `ui_args`, `server_args` and `ui_wrapper`.
The testbed prints the server arguments and return values.
It exports the return value as the shinytest2 export `res`,
with its reactives replaced by their values,
and the printed trees as `server_args` and `returns`.

### Docs

One roxygen2 topic per module,
`@name foo`, with one `@describeIn foo ...` per function,
as in the scaffold.
Document every argument; inherit with `@inheritParams` where possible.
Use `shiny::` prefixes; do not `@import shiny`.

### Try it while you write it

If the crow MCP tools are available,
use them to run the module of the working tree,
lightest first:

| Question                                                           | Tool                                                           |
| ------------------------------------------------------------------ | -------------------------------------------------------------- |
| Server logic, reactive arguments, return values, outputs as values | `module_test_server`                                           |
| Which reactives depend on which                                    | `module_test_server` with `reactlog`                           |
| Rendered HTML, JavaScript, layout                                  | `module_app_start`, then `module_app_set` and `module_app_get` |
| How the module looks                                               | `module_app_screenshot` on a running app                       |

- `module_test_server` runs `shiny::testServer()` without a browser,
  in a few seconds,
  and loads the package anew on every call.
- `module_app_start` runs Chrome and takes about ten seconds.
  The app keeps the code it started with:
  after editing the package, stop it with `module_app_stop` and start it again.
  Stop every app you start.
- Both report the server arguments and return values
  as unevaluated and evaluated trees,
  and the logs, errors first.
  Read the errors in the logs, too:
  a module can fail there without failing the tool.

## 3. Test all server logic

Test `foo_server()` with `shiny::testServer()`,
without a browser.
Every reactive, observer, output and return value must be exercised.

```r
test_that("foo_server counts by the increment", {
  increment_by <- shiny::reactiveVal(2L)
  shiny::testServer(
    foo_server,
    args = list(set_to = 10L, increment_by = increment_by),
    {
      expect_equal(session$returned(), 10L)
      session$setInputs(button = 1)
      expect_equal(session$returned(), 12L)
      increment_by(5L)
      session$setInputs(button = 2)
      expect_equal(output$out, "17")
    }
  )
})
```

- Change reactive arguments from the test,
  as with `increment_by` above.
- Inputs of child modules are namespaced: `` `bar-button` = 1 ``.
- Test that wrong argument kinds fail:
  `expect_error(foo_server("x", increment_by = 1L))`.
- If `covr` is installed,
  `covr::file_coverage("R/foo.R", "tests/testthat/test-foo.R")`
  must show every line of `foo_server()` as covered.

## 4. Screenshot the interaction

The scaffold's second test drives `foo_app()` in Chrome with shinytest2.
It screenshots only the module UI,
including what its elements show outside its box, such as dropdown menus,
but not popups in the page body, such as date pickers and modals,
because `crow::local_app_driver()` measures the testbed's module
at each screenshot.
The driver stops the app when the test ends.
Extend it with the interactions that show what the module does,
one `driver$expect_screenshot()` after each:

```r
driver$expect_screenshot()
driver$click("test_object-button")
driver$expect_screenshot()
expect_equal(driver$get_value(export = "res"), 1L)
```

- The testbed mounts the module with ID `test_object`,
  so its inputs are `test_object-<input>`.
- Keep the test's `name = "foo"`:
  screenshots are then numbered `foo-001.png`, `foo-002.png`, ...
  in `tests/testthat/_snaps/<variant>/foo/`,
  where `<variant>` is `mac` or `linux`.
- Pass the exported factory `foo_app`, not the app object `foo_app()`:
  shinytest2 then runs the working tree (via `pkgload::load_all()`),
  not an installed, possibly outdated package.
  To pass arguments, wrap the call in `crow::shinytest2_app_fn()`,
  e.g. `crow::shinytest2_app_fn(foo_app(ui_wrapper = bslib::page_fluid))`.
- For notifications (`shiny::showNotification()`) in the screenshots,
  pass `notifications = TRUE` to `crow::local_app_driver()`.
- Avoid randomness and time in the UI;
  screenshots must be identical between runs.
  The driver already shows the end state of transitions and animations.

Run the tests, then look at the screenshots.
To check the UI while you iterate, without tests:

```sh
Rscript <skill>/scripts/screenshot-module.R foo foo.png
```

Delete that file afterwards.
Commit the `_snaps/` screenshots.

## 5. Insert the screenshots into the docs

Once the screenshots are committed,
add one `@crowInsertSnaps` tag per committed variant to the module's topic:

```r
#' @crowInsertSnaps
#' foo
#' foo
#' TRUE
#' linux
```

The lines are the test file without `test-`,
the shinytest2 `name`,
whether screenshots are auto-numbered (`TRUE` for the scaffold),
and the variant.
When documenting, crow merges the numbered screenshots into an animated GIF
in `man/figures/crow_screenshots/`
and inserts it as a "Screenshots from Tests" section
(see [`crowInsertSnaps`](https://crow.maxheld.de/reference/tag_shiny.html)).
Documenting fails if no screenshots match,
so only tag variants that exist.

## 6. Check

Regenerate `NAMESPACE` and `man/` with roxygen2,
then run the project's tests and checks.
Use the project's task runner if it has one (see its `AGENTS.md` or `README.md`).
Commit `R/foo.R`, `tests/testthat/test-foo.R`, the snapshots,
and the generated `NAMESPACE` and `man/` files,
including the GIFs in `man/figures/crow_screenshots/`,
unless the project ignores and regenerates `man/` in its builds.
