# Moving from jsonlite

glazelite is meant to replace
[jsonlite](https://CRAN.R-project.org/package=jsonlite) where it is
used: the same functions, the same arguments and, with a few deliberate
exceptions, the same results. jsonlite 2.0.0 is the reference. This
vignette shows how to switch and lists every place where the two
packages differ, with the reason for each.

## Switching

Replace [`library(jsonlite)`](https://jeroen.r-universe.dev/jsonlite)
with [`library(glazelite)`](https://ninohardt.github.io/glazelite/), or
`jsonlite::` with `glazelite::`. In a package, change
`Imports: jsonlite` to `Imports: glazelite`, together with the
`importFrom()` lines in `NAMESPACE`.

``` r

library(glazelite)

df <- data.frame(id = 1:2, name = c("Ada", "Grace"), score = c(9.5, NA))
json <- toJSON(df)
json
#> [{"id":1,"name":"Ada","score":9.5},{"id":2,"name":"Grace"}]
fromJSON(json)
#>   id  name score
#> 1  1   Ada   9.5
#> 2  2 Grace    NA
```

These functions are covered:
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md),
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
[`parse_json()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
[`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md),
[`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md),
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md),
[`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md),
[`unbox()`](https://ninohardt.github.io/glazelite/reference/unbox.md),
[`prettify()`](https://ninohardt.github.io/glazelite/reference/prettify.md),
[`minify()`](https://ninohardt.github.io/glazelite/reference/prettify.md),
[`validate()`](https://ninohardt.github.io/glazelite/reference/prettify.md),
[`flatten()`](https://ninohardt.github.io/glazelite/reference/flatten.md),
[`rbind_pages()`](https://ninohardt.github.io/glazelite/reference/rbind_pages.md),
[`serializeJSON()`](https://ninohardt.github.io/glazelite/reference/serializeJSON.md),
[`unserializeJSON()`](https://ninohardt.github.io/glazelite/reference/serializeJSON.md),
[`base64_enc()`](https://ninohardt.github.io/glazelite/reference/base64_enc.md),
[`base64_dec()`](https://ninohardt.github.io/glazelite/reference/base64_enc.md),
[`base64url_enc()`](https://ninohardt.github.io/glazelite/reference/base64_enc.md),
[`base64url_dec()`](https://ninohardt.github.io/glazelite/reference/base64_enc.md),
[`as_gzjson_raw()`](https://ninohardt.github.io/glazelite/reference/as_gzjson_raw.md),
[`as_gzjson_b64()`](https://ninohardt.github.io/glazelite/reference/as_gzjson_raw.md),
[`parse_gzjson_raw()`](https://ninohardt.github.io/glazelite/reference/as_gzjson_raw.md)
and
[`parse_gzjson_b64()`](https://ninohardt.github.io/glazelite/reference/as_gzjson_raw.md).

[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
takes jsonlite’s arguments in jsonlite’s order, and jsonlite’s other
options (`always_decimal`, `rownames`, `keep_vec_names`, `UTC`,
`time_format`, `json_verbatim`, …) by name. As in jsonlite, an argument
name it does not know is ignored.
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
reads text, file paths, URLs, connections and compressed files, as
jsonlite does.
[`serializeJSON()`](https://ninohardt.github.io/glazelite/reference/serializeJSON.md)
writes the same text as jsonlite, and each package reads what the other
wrote.

## Two defaults

Two defaults differ on purpose. They are what most code wants.

- **Numbers keep all their digits.** jsonlite rounds to four decimal
  places by default, so small numbers become `0`, a problem reported in
  several of its issues (#443, \#460, \#363, \#184). glazelite writes
  each double as the shortest text that reads back as the same value.
- **Missing and non-finite numbers are `null`.** jsonlite writes the
  strings `"NA"`, `"NaN"` and `"Inf"`, which other programs read as
  text.

Give both arguments for jsonlite’s output:

``` r

x <- c(pi, 2e-5, NA)
toJSON(x)
#> [3.141592653589793,2E-5,null]
toJSON(x, digits = 4, na = "string")
#> [3.1416,0,"NA"]
```

jsonlite gives `[3.1416,0,"NA"]` for `x`.

## Choices that follow jsonlite’s issues

Where users of jsonlite have reported a behaviour as a problem,
glazelite does what they asked for. The numbers are issues and pull
requests at <https://github.com/jeroen/jsonlite>. In the package’s
GitHub repository, `tools/jsonlite-issues.R` runs these examples with
both packages.

| Issues | Call | jsonlite 2.0.0 | glazelite |
|:---|:---|:---|:---|
| \#443, \#460, \#363 | `toJSON(c(2e-5, 0.12345))` | `[0,0.1234]` | `[2E-5,0.12345]` |
| \#402, \#314, \#245, PR \#318 | `fromJSON('["NA","NA"]')` | `c(NA, NA)` | `c("NA", "NA")` |
| \#395, \#317, PR \#478 | `fromJSON("[77.87]")` with a decimal comma locale | `77` | `77.87` |
| \#479 | `toJSON(structure(1:2, class = "foo"), force = TRUE)` | [`{}`](https://rdrr.io/r/base/Paren.html) | `[1,2]` |
| \#399, PR \#476 | `toJSON(1 + 2i, digits = NA)` | error | `["1+2i"]` |
| \#194, \#192 | a date-time with `POSIXt = "mongo", auto_unbox = TRUE` | `[{"$date":...}]` | `{"$date":...}` |
| \#432 | [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md) of an R6 object that fails | the object loses its class | the object is unchanged |
| PR \#473, \#474 | text nested 40,000 levels deep | R crashes | an error near 1000 levels |

The string `"NA"` is the country code of Namibia, and staying a string
is the reason most of those reports give. The `#479` case matters from R
4.6 on, where [`summary()`](https://rdrr.io/r/base/summary.html) of a
character vector returns such an integer vector.

## Other differences

When writing:

- With the default `digits = NA`, exponents are written as `1E20` rather
  than `1e+20`. Both are valid JSON for the same number.
- A list with a class of its own is written as a list; jsonlite needs
  `force = TRUE` for it.
- [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  uses `auto_unbox = TRUE` unless told otherwise, so a list column
  element of length one is written as a single value.

When reading:

- Arrays of mixed types stay lists instead of being coerced to
  character. So do arrays of records with a `null` element, or in which
  a field holds values of different types, where jsonlite returns a data
  frame. With `bigint_as_char = TRUE`, a large integer next to strings
  still counts as a number, so such an array stays a list too.
- Number spelling affects the R type. For example, `1e2` becomes `100L`,
  while `1.0` and `100e-2` become doubles.
- A repeated key keeps its last value; jsonlite keeps both.
- `{"$date": ...}` objects are not turned into date-times.
- Comments are an error, as JSON has no comments; jsonlite skips them.
- [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
  also reads text connections, which jsonlite rejects.

``` r

str(fromJSON('[1, "a", true]'))
#> List of 3
#>  $ : int 1
#>  $ : chr "a"
#>  $ : logi TRUE
str(fromJSON("1e2"))
#>  int 100
str(fromJSON("1.0"))
#>  num 1
```

## Arguments jsonlite does not have

[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
reads a file path as UTF-8, which is what JSON requires, and does not
convert it. For a file in another encoding, name it, as in
`stream_in(path, encoding = "latin1")`; R then converts the text while
reading, which is several times slower.

In a data frame, a field that holds objects becomes a data frame column
with one column for every key, as in jsonlite. Where the keys are data,
as in `{"id": 1, "score": {"ann": 3}}` in one record and
`{"id": 2, "score": {"bob": 5}}` in the next, that column gets one
mostly empty column per key; 8000 such records need about 250 MB. With
`nestedDataFrame = FALSE`,
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
[`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
and
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
return such a field as a list column of named lists instead:

``` r

txt <- '[{"id": 1, "score": {"ann": 3}}, {"id": 2, "score": {"bob": 5}}]'
str(fromJSON(txt))
#> 'data.frame':    2 obs. of  2 variables:
#>  $ id   : int  1 2
#>  $ score:'data.frame':   2 obs. of  2 variables:
#>   ..$ ann: int  3 NA
#>   ..$ bob: int  NA 5
str(fromJSON(txt, nestedDataFrame = FALSE))
#> 'data.frame':    2 obs. of  2 variables:
#>  $ id   : int  1 2
#>  $ score:List of 2
#>   ..$ :List of 1
#>   .. ..$ ann: int 3
#>   ..$ :List of 1
#>   .. ..$ bob: int 5
```

## Compared with yyjsonr

[yyjsonr](https://CRAN.R-project.org/package=yyjsonr), another fast JSON
package for R, has its own interface (`write_json_str()`,
`read_json_str()`, options objects), and what it writes differs from
jsonlite in places. With default options (jsonlite with `digits = NA`,
yyjsonr 0.1.22):

| R object | jsonlite and glazelite | yyjsonr |
|:---|:---|:---|
| `c(1.5, 2)` | `[1.5,2]` | `[1.5,2.0]` |
| `array(1:4)` | `[1,2,3,4]` | error |
| `array(1:12, c(2, 3, 2))` | `[[[1,7],[3,9],[5,11]],[[2,8],[4,10],[6,12]]]` | `[[[1,3,5],[2,4,6]],[[7,9,11],[8,10,12]]]` |
| `array(1:16, c(2, 2, 2, 2))` | four nested levels | error: more than three dimensions |
| `array(integer(), c(2, 0, 3))` | `[[],[]]` | `[[[],[]],[[],[]],[[],[]]]` |
| data frame with a 2 x 2 matrix column `m` | `[{"id":1,"m":[1,3]},{"id":2,"m":[2,4]}]` | `[{"id":1,"m":1},{"id":2,"m":2}]` |
| `data.frame(id = 1:2, v = c(NA, 2.5))` | `[{"id":1},{"id":2,"v":2.5}]` | `[{"id":1,"v":null},{"id":2,"v":2.5}]` |

## From glazelite 0.3.0

Version 0.4.0 changed some results of 0.3.0 to match jsonlite: repeated
names give unique keys, `_row` becomes row names, and the arguments of
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
and
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
are in jsonlite’s order. The list is in `NEWS.md`, under “Changes that
can break existing code”.
