# Read TOML

`fromTOML()` reads TOML text and `readTOML()` reads a TOML file. A
document gives the R object that
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
gives for the same data written as JSON: tables become named lists,
arrays become vectors, and an array of tables becomes a data frame. The
arguments are those of
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
and mean the same.

## Usage

``` r
fromTOML(
  txt,
  simplifyVector = TRUE,
  simplifyDataFrame = simplifyVector,
  simplifyMatrix = simplifyVector,
  nestedDataFrame = TRUE
)

readTOML(
  path,
  simplifyVector = TRUE,
  simplifyDataFrame = simplifyVector,
  simplifyMatrix = simplifyVector,
  nestedDataFrame = TRUE
)
```

## Arguments

- txt:

  TOML text: one string, or a character vector with one element for each
  line. A file path is not read; use `readTOML()` for a file.

- simplifyVector:

  Simplify arrays of scalar values to atomic vectors.

- simplifyDataFrame:

  Simplify arrays of records to data frames.

- simplifyMatrix:

  Simplify regular arrays of arrays to matrices and higher-dimensional
  arrays. Has no effect unless `simplifyVector` is also `TRUE`.

- nestedDataFrame:

  In a data frame, whether a field that holds tables becomes a data
  frame column, as in jsonlite, or, if `FALSE`, a list column of named
  lists. Has no effect unless `simplifyDataFrame` is `TRUE`. See the
  section Simplification of
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md).

- path:

  Path of a TOML file.

## Value

A named list.

## Details

TOML has values that JSON lacks:

- A date such as `1979-05-27` becomes a `Date`.

- A date with a time becomes a `POSIXct` in the time zone `"UTC"`. One
  written without an offset, such as `1979-05-27T07:32:00`, is read as
  if it were UTC, so that the result does not depend on the time zone of
  the computer.

- A time of day alone, such as `07:32:00`, stays a string.

- The second 60 is a leap second and is read as the first second of the
  next minute, as
  [`as.POSIXct()`](https://rdrr.io/r/base/as.POSIXlt.html) reads it. In
  a date and time with an offset it must be 23:59:60 in UTC on the last
  day of a month, as RFC 3339 requires; elsewhere it is an error.

- The floats `inf` and `nan` become `Inf` and `NaN`.

An array of dates becomes a `Date` vector, and a key that holds a date
in every table of an array of tables becomes a `Date` column. An array
of arrays of dates becomes a list with one `Date` vector for each inner
array, at any depth, because a matrix cannot hold dates. An array that
mixes dates with other strings, or dates with dates that have a time,
holds them as strings, written as in the document. An integer outside
the range of R's integers becomes a double, as in
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md).

The reader follows TOML 1.1. A key that is defined twice is an error, as
the format requires, and so is text that is not valid UTF-8. A string or
a key with the character U+0000 is an error as well, because R strings
cannot hold it. Errors name the line of the document. A line end inside
a multi-line string is read as `"\n"`, also where the file ends its
lines with a carriage return and a line feed.

## Examples

``` r
if (glazelite_available()) {
  fromTOML('
  title = "Example"
  released = 2026-12-14

  [server]
  ports = [8001, 8002]

  [[user]]
  name = "Ann"
  admin = true

  [[user]]
  name = "Bob"
  admin = false
  ')
}
#> $title
#> [1] "Example"
#> 
#> $released
#> [1] "2026-12-14"
#> 
#> $server
#> $server$ports
#> [1] 8001 8002
#> 
#> 
#> $user
#>   name admin
#> 1  Ann  TRUE
#> 2  Bob FALSE
#> 
```
