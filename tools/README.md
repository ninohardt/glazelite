# Tools

Scripts for maintaining glazelite. They are run by hand and are not part of
the source package (`tools/` is in `.Rbuildignore`), so CRAN never runs
them. Each script describes its arguments at the top. Run them from the
package root. Point `R_LIBS` at a library to use a particular build of
glazelite.

## Checks beyond `tests/`

The scripts in `tests/` run on every `R CMD check`, CRAN's included, and are
kept fast. Their slow parts run only when `GLAZELITE_TEST_GCTORTURE` is set:

```sh
GLAZELITE_TEST_GCTORTURE=1 Rscript tests/parity-writer.R
```

These checks are larger, or need things CRAN does not have:

| script | what it checks |
|---|---|
| `sanitizers.sh` | On Linux: `R CMD check --as-cran`, then every test script, the conformance suites and gctorture under AddressSanitizer and UndefinedBehaviorSanitizer, then valgrind if installed |
| `compare-versions.R` | What two builds return, over about 14,000 reader and writer cases, for example the CRAN release against the working tree. Every difference should be listed in `NEWS.md` |
| `jsonlite-issues.R` | The examples from jsonlite's GitHub issues that glazelite's choices rest on, with what each package gives |
| `toml-test.R` | `fromTOML()` and `toTOML()` against the TOML test suite |
| `yaml-test.R` | `fromYAML()` and `toYAML()` against the YAML test suite |
| `large-files.R` | Files above 2 GiB, written and read back |

## Speed

| script | what it times |
|---|---|
| `benchmark.R` | Large inputs, against jsonlite and yyjsonr; the README's table |
| `bench-detail.R` | Small calls and nested shapes, where per-call and per-object costs show; compares builds |

## Maintenance

| script | what it does |
|---|---|
| `vendor-glaze.R` | Copies the needed Glaze headers into `inst/include`, removes diagnostic pragmas and applies `glaze-patches/` |
| `glaze-patches/` | glazelite's changes to Glaze's YAML reader |
| `make-test-fixtures.R` | Regenerates `tests/fixtures/v0.1.2.rds` from glazelite 0.1.2 |
| `hexsticker.R` | Draws the logo |
| `r-universe/` | Registry entry for testing an Intel Mac binary |

## Before a release

1. `R CMD check --as-cran` on Windows, and `tools/sanitizers.sh` on Linux.
2. `tools/compare-versions.R` against the CRAN release; every difference
   is in `NEWS.md`.
3. `tools/bench-detail.R` against the CRAN release, to catch slowdowns.
4. `tools/large-files.R` where there is room.
