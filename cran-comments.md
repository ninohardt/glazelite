## Submission

This is an update of glazelite 0.1.2, which was published on 2026-12-12.
It follows so soon because it addresses the installation errors that the
CRAN check page shows for 0.1.2 on three macOS flavors.

As requested when 0.1.2 was accepted, the single quotes around JSON are
removed from the title and description; only the software and package
names 'Glaze' and 'jsonlite' are quoted.

## CRAN check results for 0.1.2

0.1.2 fails to install on r-release-macos-x86_64, r-oldrel-macos-x86_64 and
r-oldrel-macos-arm64. The logs show two different causes:

* r-release-macos-x86_64 and r-oldrel-macos-x86_64 (Apple clang 14.0.3,
  macOS 11.3 SDK): the C++ standard library has no C++20 concepts
  (`no member named 'same_as' in namespace 'std'`), which the bundled 'Glaze'
  library needs.
* r-oldrel-macos-arm64: R passes `-std=gnu++23`, and the compiler in use
  (Apple clang 14.0.3) rejects that option
  (`invalid value 'gnu++23' in '-std=gnu++23'`).

0.2.0 installs in both situations, but without its JSON reader and writer:

* `src/glazelite.h` checks the library's feature test macro. Without C++20
  concepts, the 'Glaze' headers are not included and the entry points are
  compiled as stand-ins that stop with an explanatory error.
* A new `configure` script compiles a one-line file with R's C++23 compiler,
  without and with R's C++23 flag. Only if the flag alone makes it fail, the
  package is built as C++17 with the same stand-ins. `src/Makevars` is
  generated from `src/Makevars.in`; `cleanup` removes it.

On such a build the functions report that the package is not available, a
startup message says so, and the new `glazelite_available()` returns
`FALSE`. Examples are skipped there, and of the tests only the one that
checks these stand-ins runs. I expect the three flavors to
change from ERROR to OK with a package that installs but cannot read or
write JSON; users of those binaries are told how to check and what to do.

I could not test with Apple clang 14 and the macOS 11.3 SDK; I found no
service that offers them. What I could do instead:

* The second situation was reproduced on macOS (arm64) with R 4.5.3 from
  CRAN, which passes `-std=gnu++23`, and clang 15.0.7 from Homebrew, which
  rejects that option with the same message as Apple clang 14.0.3.
  `configure` selected the C++17 build and `R CMD check` gave Status: OK.
* Both situations are simulated in continuous integration: one job builds
  with the feature test forced off, and one job builds with a C++23 flag
  that the compiler rejects and verifies that `configure` selects the C++17
  build.

## Test environments

* Windows 10 x64, R 4.5.2 and R 4.6.2, Rtools45 (GCC 14.2.0), local
* win-builder, Windows Server 2022 x64, R-devel (2026-12-12 r91071),
  GCC 14.3.0
* GitHub Actions, Ubuntu 26.04, GCC 15.2.0: R-devel (2026-12-12 r91071),
  R 4.6.2 and R 4.5.3
* GitHub Actions, macOS 26 (arm64), Apple clang 21.0.0, R 4.6.2
* GitHub Actions, macOS 15 (arm64), R 4.5.3: Apple clang 17.0.0 (normal
  build) and Homebrew clang 15.0.7 (C++17 build, see above)
* GitHub Actions, Windows Server 2022 x64, GCC 14.3.0, R 4.6.2
* R-hub Linux containers, R-devel (2026-12-11 r91059 and 2026-12-12
  r91066): gcc16 (GCC 16.2.1), clang23 (clang 23.1.8), gcc-asan, clang-asan,
  clang-ubsan and valgrind, all with status OK and without findings

## R CMD check results

0 errors | 0 warnings | 1 note

* checking CRAN incoming feasibility ... NOTE
  Days since last update

  See "Submission" above.

## C++ standard

`SystemRequirements` no longer contains the token `C++23`. R 4.6 warns when
that field and `CXX_STD` in Makevars name different standards, which is the
case when `configure` selects the C++17 build. The standard is now given by
`CXX_STD` alone (`src/Makevars.in`, `src/Makevars.win`), and
`SystemRequirements` describes the requirement in words.

## Reverse dependencies

There are none.

## Bundled code

Unchanged from 0.1.2: a subset of the header-only C++ library 'Glaze'
(<https://github.com/stephenberry/glaze>, MIT license) under
`inst/include/glaze`, with the copyright holders listed in `Authors@R` and
`inst/COPYRIGHTS`.
