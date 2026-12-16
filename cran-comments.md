<!--
Draft for 0.3.0, prepared 2026-12-15, test environments complete on
2026-12-16 for commit 6ce6535. Before the submission:
  * check "Reverse dependencies" against CRAN on that day;
  * check "Days since last update" against the final check output.
-->

## Submission

This is an update of glazelite 0.2.0, which was published on 2026-12-14.
It follows so soon because 0.2.0 has a defect on Windows: `read_json()`,
`fromJSON()` with a file path and `stream_in()` with a file path cannot
read a file of 2 GiB or more. They stop with the error "cannot read JSON
file"; no wrong data is returned. Files of that size are the reason the
package exists, so I would not like to leave the defect in the released
version for long.

0.2.0 read the whole file with one call, which the C++ library on Windows
refuses above 2^31 - 1 bytes. 0.3.0 reads in pieces of 64 MiB. The package
tests cannot hold files of that size, so `tools/large-files.R` (not part of
the source package) writes and reads files above 2 GiB and above 4 GiB and
compares every value. It passed on Windows and on Linux with this version.

A second defect is fixed: with a `digits` argument, some numbers were
written with the decimal separator of the C locale for numbers
(`LC_NUMERIC`), so with a comma where a session had changed that locale from
R's default. `tests/robustness.R` checks this where a locale with a decimal
comma exists.

The update also contains what was finished since: readers and writers for
TOML and YAML (`fromTOML()`, `toTOML()`, `fromYAML()`, `toYAML()` and the
file versions `readTOML()`, `writeTOML()`, `readYAML()`, `writeYAML()`), a
faster `stream_in()` with a `handler`, and a new argument `encoding` of
`stream_in()`. See NEWS.md.

## R CMD check results

0 errors | 0 warnings | 1 note

* checking CRAN incoming feasibility ... NOTE
  Days since last update: 2
  Possibly misspelled words in DESCRIPTION: TOML

  For the days since the last update, see "Submission" above. TOML is the
  name of a configuration file format and is spelled correctly.

## Test environments

* Windows 10 x64, R 4.5.2 and R 4.6.2, Rtools45 (GCC 14.2.0), local
* Ubuntu 24.04, R 4.5.1, GCC 13.3.0, local; also built with
  `-fsanitize=address,undefined`, all tests without a report
* win-builder, R-devel (2026-12-15 r91103 ucrt), GCC 14.3.0
* GitHub Actions: Ubuntu (R-devel, release, oldrel-1; GCC 15.2.0), macOS
  arm64 (R release, Apple clang 21.0.0), Windows (R release)
* R-hub, R-devel: gcc15, gcc16, clang20, clang23 (with libc++),
  ubuntu-clang, gcc-asan, clang-asan, clang-ubsan, valgrind, lto, nold,
  nosuggests, donttest, windows, macos-arm64 (Apple clang 21.0.0). No
  report from a sanitizer or from valgrind, and no compiler warning from
  the package's sources.

## Systems without a C++23 compiler or without C++20 concepts

Unchanged from 0.2.0: on such a system the package installs without its
readers and writers, `glazelite_available()` returns `FALSE`, and every
function that needs them stops with an explanatory error. This now also
holds for the TOML and YAML functions; `tests/availability.R` checks each of
them on such a build. The CRAN check page shows 0.2.0 with status OK on all
macOS flavors. R-hub's `c23` and `noremap` containers (clang 16, which
rejects `-std=gnu++23`) build 0.3.0 in this way.

## Reverse dependencies

There are none.

## Bundled code

The bundled subset of the header-only C++ library 'Glaze'
(<https://github.com/stephenberry/glaze>, MIT license) under
`inst/include/glaze` is at the same commit as in 0.2.0 and now also contains
the TOML and YAML headers of that library. They add no copyright holders.

Five changes were made to one of these headers, `yaml/read.hpp`. All are
described in `inst/COPYRIGHTS`, and every changed block is marked in the
file:

* The change that pull request 3135 of the 'Glaze' repository proposes,
  which upstream has not merged yet. With it a plain YAML value such as
  `30 days` is read as a string and is not an error.
* Four changes of my own: the handling of a YAML anchor that stands alone
  on its line, without which some valid documents are read with a wrong
  structure; only the number forms of the YAML 1.2 core schema are read as
  numbers, so `1_000` and `0b11` are strings; a block scalar that ends the
  text without a line break gets none; and a flow sequence may hold single
  pairs, as in `[a: 1, b: 2]`.

The other changes to the upstream files are those of 0.2.0 (lines that
disable compiler diagnostics are removed).
