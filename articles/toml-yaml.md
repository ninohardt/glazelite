# TOML and YAML

From version 0.3.0 on, glazelite also reads and writes TOML and YAML,
two of the other formats that Glaze supports. The aim is that standard R
objects can be written and read back unchanged, as far as each format
allows, with the same rules as for JSON. The discussion is in [issue
1](https://github.com/ninohardt/glazelite/issues/1).

``` r

library(glazelite)
```

## TOML

``` r

fromTOML('
released = 2026-12-14

[[user]]
name = "Ann"
admin = true

[[user]]
name = "Bob"
admin = false
')
#> $released
#> [1] "2026-12-14"
#> 
#> $user
#>   name admin
#> 1  Ann  TRUE
#> 2  Bob FALSE
```

[`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
takes text and
[`readTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
a file. The result is what
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
returns for the same data, with the same arguments. A TOML date becomes
a `Date`, a date with a time a `POSIXct` in UTC, and `inf` and `nan`
become `Inf` and `NaN`. The reader follows TOML 1.1. Of the 720 tests of
the public [toml-test](https://github.com/toml-lang/toml-test) suite it
rejects all 502 invalid documents and reads 214 of the 218 valid ones as
expected; the other 4 contain the character U+0000, which R strings
cannot hold, and are an error. Three more differences come from R’s
types: an integer outside R’s integer range is a double, a time of day
alone is a string, and a date with a time and no offset is read as UTC.

[`toTOML()`](https://ninohardt.github.io/glazelite/reference/toTOML.md)
gives text and
[`writeTOML()`](https://ninohardt.github.io/glazelite/reference/toTOML.md)
writes a file:

``` r

config <- list(
  title = "Example",
  released = as.Date("2026-12-14"),
  server = list(host = "localhost", ports = c(8001L, 8002L)),
  user = data.frame(name = c("Ann", "Bob"), admin = c(TRUE, FALSE))
)
toTOML(config)
#> title = "Example"
#> released = 2026-12-14
#> 
#> [server]
#> host = "localhost"
#> ports = [8001, 8002]
#> 
#> [[user]]
#> name = "Ann"
#> admin = true
#> 
#> [[user]]
#> name = "Bob"
#> admin = false

identical(fromTOML(toTOML(config)), config)
#> [1] TRUE
```

An object means for TOML what it means for
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md):
a named list is a table, a data frame an array of tables, a matrix an
array of arrays. TOML has no place for a plain value after a section,
and the argument `layout` says what happens to a table that a plain
value follows. With `"ordered"`, the default, the members of a list keep
their order and such a table is written with dotted keys
(`server.host = "localhost"`), so that the list is read back as it was.
With `"sections"` every table is a section and the plain values of each
table are written first:

``` r

settings <- list(server = list(host = "localhost"), debug = FALSE)
toTOML(settings)
#> server.host = "localhost"
#> debug = false
toTOML(settings, layout = "sections")
#> debug = false
#> 
#> [server]
#> host = "localhost"
```

TOML has no missing value either: a missing cell of a data frame is left
out of its row and read back as missing, and `NA` or `NULL` anywhere
else is an error. Each of the 214 valid documents of the toml-test suite
that
[`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
reads is written and read back unchanged when it is read as a list
(`simplifyVector = FALSE`). With the default arguments 213 are: in one,
a list of single values is written like a vector and comes back as a
vector.

## YAML

``` r

fromYAML("
title: Example
answer: yes
expires: 30 days
users:
  - name: Ann
    admin: true
  - name: Bob
    admin: false
")
#> $title
#> [1] "Example"
#> 
#> $answer
#> [1] "yes"
#> 
#> $expires
#> [1] "30 days"
#> 
#> $users
#>   name admin
#> 1  Ann  TRUE
#> 2  Bob FALSE
```

[`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
takes text and
[`readYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
a file. The result is what
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
returns for the same data, with the same arguments. Plain values follow
YAML 1.2, so `yes`, `no`, `on` and `off` are strings and not logical
values as in YAML 1.1, a key `y` stays `y`, and `1e3` is a number. Dates
stay strings, because YAML 1.2 has no type for them. Anchors and aliases
are resolved. Text that holds several documents is an error, and a key
that a mapping gives more than once keeps its last value, as in
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
with a warning that names it.

The reader is Glaze’s, with changes that Glaze does not have: a value
that starts like a number and goes on, such as `30 days` or `1,000`, is
a string and not a syntax error (a pull request that Glaze has not
merged yet); the content below an anchor that stands alone on its line
is read as the value of that anchor; only the numbers of the YAML 1.2
core schema are numbers, so `1_000` and `0b11` are strings; a block
scalar that ends the text without a line break gets none; and a flow
sequence may hold single pairs, as in `[a: 1, b: 2]`. Of the 402 tests
of the public [yaml-test-suite](https://github.com/yaml/yaml-test-suite)
it rejects all 94 invalid documents and reads 254 of the 256 valid
documents that have a JSON form as expected; the 18 valid streams of
several documents are the error described above. The other two end in a
block scalar without a final line break: the suite expects one at its
end, and glazelite, like the yaml package, adds none. Mappings and
sequences can be nested 64 levels deep.

``` r

config <- list(
  title = "Example",
  answer = "yes",
  server = list(host = "localhost", ports = c(8001L, 8002L)),
  users = data.frame(name = c("Ann", "Bob"), admin = c(TRUE, FALSE))
)
toYAML(config)
#> title: Example
#> answer: "yes"
#> server:
#>   host: localhost
#>   ports: [8001, 8002]
#> users:
#>   - name: Ann
#>     admin: true
#>   - name: Bob
#>     admin: false

identical(fromYAML(toYAML(config)), config)
#> [1] TRUE
```

[`toYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
returns text and
[`writeYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
writes a file. An object means for YAML what it means for
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md):
a named list is a mapping, a data frame a sequence of mappings, a matrix
a sequence of sequences. The layout follows from the kind of each value:
a mapping is a block, a vector is one line, and any other sequence is a
block.

A string is put in quotes wherever some YAML reader could take it for
something else. That includes the words and forms that readers of YAML
1.1, such as the yaml package and PyYAML, turn into logical values,
numbers and dates: `"yes"`, `"no"`, `"on"`, `"null"`, `"1e3"`,
`"2026-12-14"`. A file written by
[`writeYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
therefore reads the same there as in
[`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md).
`Inf`, `-Inf` and `NaN` are written as `.inf`, `-.inf` and `.nan`, and
`NA` and `NULL` as `null`, also in the rows of a data frame. A `Date`
and a `POSIXct` are written as a date and a time in UTC without quotes,
and come back from
[`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
as strings.

[`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
reads vectors, matrices, data frames and lists of them back as they
were. What is not kept is what
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
and
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
do not keep either, and the help page of
[`toYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
lists it. As in
[`toTOML()`](https://ninohardt.github.io/glazelite/reference/toTOML.md),
`auto_unbox` is `TRUE` by default.
