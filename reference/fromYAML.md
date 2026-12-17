# Read YAML

`fromYAML()` reads YAML text and `readYAML()` reads a YAML file. A
document gives the R object that
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
gives for the same data written as JSON: mappings become named lists,
sequences become vectors, and a sequence of mappings becomes a data
frame. The arguments are those of
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
and mean the same.

## Usage

``` r
fromYAML(
  txt,
  simplifyVector = TRUE,
  simplifyDataFrame = simplifyVector,
  simplifyMatrix = simplifyVector,
  nestedDataFrame = TRUE
)

readYAML(
  path,
  simplifyVector = TRUE,
  simplifyDataFrame = simplifyVector,
  simplifyMatrix = simplifyVector,
  nestedDataFrame = TRUE
)
```

## Arguments

- txt:

  YAML text: one string, or a character vector with one element for each
  line. A file path is not read; use `readYAML()` for a file.

- simplifyVector:

  Simplify arrays of scalar values to atomic vectors.

- simplifyDataFrame:

  Simplify arrays of records to data frames.

- simplifyMatrix:

  Simplify regular arrays of arrays to matrices and higher-dimensional
  arrays. Has no effect unless `simplifyVector` is also `TRUE`.

- nestedDataFrame:

  In a data frame, whether a field that holds mappings becomes a data
  frame column, as in jsonlite, or, if `FALSE`, a list column of named
  lists. Has no effect unless `simplifyDataFrame` is `TRUE`. See the
  section Simplification of
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md).

- path:

  Path of a YAML file.

## Value

An R object: a named list for a mapping, a vector, a list or a data
frame for a sequence, a vector of length one for a single value, and
`NULL` for an empty document.

## Details

Plain values are read by the rules of YAML 1.2 (its core schema), which
are not those of YAML 1.1 that some other readers follow:

- `true` and `false` are logical values, in the spellings `true`, `True`
  and `TRUE`. The words `yes`, `no`, `on`, `off`, `y` and `n` are
  strings.

- `null`, `Null`, `NULL`, `~` and a value that is left out are null:
  `NULL` in a list, and a missing value in a vector or a data frame.

- Numbers are integers and doubles as in
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
  so an integer outside the range of R's integers becomes a double.
  `0x1F` and `0o17` are integers, `.inf`, `-.inf` and `.nan` are `Inf`,
  `-Inf` and `NaN`, and `1e3` is the number 1000. Forms of YAML 1.1 are
  strings: `1_000` (with an underscore), `0b11` (binary), `-0x1F` and
  `0X1F`.

- Everything else is a string, and so are dates and times: YAML 1.2 has
  no type for them.

Anchors and aliases are resolved, so a value that is defined once and
used in several places is there in each of them. A merge key (`<<`) is
not part of YAML 1.2 and is read as an ordinary key with that name. A
key that is not a string is read as its text: the key `1` gives the name
`"1"`.

A document gives one R object. Text that holds several documents is an
error that names the line on which the second one begins. An empty
document gives `NULL`.

A key that a mapping gives more than once is an error in YAML. As in
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
the last value is kept; `fromYAML()` gives a warning that names the
first such key.

Text that is not valid UTF-8 is an error, and so is a string or a key
with the character U+0000, which R strings cannot hold. Sequences and
mappings can be nested 64 levels deep. Errors name the line of the
document.

The reader is the one of the 'Glaze' library. It ignores a tag that an
application defines, such as `!mytype`: a mapping or a sequence with
such a tag is read as it is written, and a single value as a string. Of
the tags of YAML itself, `!!str` makes a plain value a string;
`!!binary` data stays the text it is written as.

## See also

[`toYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
and
[`writeYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
to write YAML,
[`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
for TOML.

## Examples

``` r
if (glazelite_available()) {
  fromYAML("
  title: Example
  answer: yes        # a string in YAML 1.2
  server:
    ports: [8001, 8002]
  users:
    - name: Ann
      admin: true
    - name: Bob
      admin: false
  ")
}
#> $title
#> [1] "Example"
#> 
#> $answer
#> [1] "yes"
#> 
#> $server
#> $server$ports
#> [1] 8001 8002
#> 
#> 
#> $users
#>   name admin
#> 1  Ann  TRUE
#> 2  Bob FALSE
#> 
```
