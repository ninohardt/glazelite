# Is glazelite usable on this system?

glazelite is built on the 'Glaze' C++ library, which needs a C++23
compiler and a C++ standard library that provides the C++20 concepts.
Some build systems do not have them: the binary packages that CRAN
builds for Intel Macs use the macOS 11 SDK, whose standard library is
too old, and a compiler can be too old to accept the option with which R
selects C++23. On such a system the package still installs, so that
packages and scripts that merely mention it keep working, but it
contains no reader or writer for JSON, TOML or YAML. Every function that
needs them, such as
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
and
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
then stops with an error that says so, and a message is shown when the
package is attached.

## Usage

``` r
glazelite_available()
```

## Value

`TRUE` if the package can read and write, `FALSE` if it was built
without that ability.

## Details

Use this function to choose another JSON package where glazelite cannot
run. Installing glazelite from source with a current compiler toolchain
(for example a recent Xcode on macOS) gives a working package.

## Examples

``` r
glazelite_available()
#> [1] TRUE

if (glazelite_available()) {
  toJSON(1:3)
}
#> [1,2,3]
```
