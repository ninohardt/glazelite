# Compressed JSON

Write JSON text compressed with zlib, as a raw vector or as base64 text,
and read it back, as
[`jsonlite::as_gzjson_raw()`](https://rdrr.io/pkg/jsonlite/man/gzjson.html)
and its relatives do. The JSON text is that of
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
and is read with
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
with their arguments and defaults; the compression is that of
[`memCompress()`](https://rdrr.io/r/base/memCompress.html) with
`type = "gzip"`, which writes the zlib format (RFC 1950), the same bytes
as jsonlite for the same JSON text. `parse_gzjson_raw()` also reads the
gzip format (RFC 1952).

## Usage

``` r
as_gzjson_raw(x, ...)

as_gzjson_b64(x, ...)

parse_gzjson_raw(buf, ...)

parse_gzjson_b64(b64, ...)
```

## Arguments

- x:

  An R object, as for
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md).

- ...:

  Arguments passed on to
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  or
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md).

- buf:

  A raw vector with the compressed JSON text.

- b64:

  Base64 text of the compressed JSON text, as for
  [`base64_dec()`](https://ninohardt.github.io/glazelite/reference/base64_enc.md).

## Value

`as_gzjson_raw()` a raw vector, `as_gzjson_b64()` a string,
`parse_gzjson_raw()` and `parse_gzjson_b64()` the R object.

## Examples

``` r
buf <- as_gzjson_raw(mtcars)
length(buf)
#> [1] 1011
head(parse_gzjson_raw(buf))
#>                    mpg cyl disp  hp drat    wt  qsec vs am gear carb
#> Mazda RX4         21.0   6  160 110 3.90 2.620 16.46  0  1    4    4
#> Mazda RX4 Wag     21.0   6  160 110 3.90 2.875 17.02  0  1    4    4
#> Datsun 710        22.8   4  108  93 3.85 2.320 18.61  1  1    4    1
#> Hornet 4 Drive    21.4   6  258 110 3.08 3.215 19.44  1  0    3    1
#> Hornet Sportabout 18.7   8  360 175 3.15 3.440 17.02  0  0    3    2
#> Valiant           18.1   6  225 105 2.76 3.460 20.22  1  0    3    1

b64 <- as_gzjson_b64(list(id = 1L, tags = c("a", "b")), auto_unbox = TRUE)
b64
#> [1] "eJwBGQDm/3siaWQiOjEsInRhZ3MiOlsiYSIsImIiXX1brQb9"
parse_gzjson_b64(b64)
#> $id
#> [1] 1
#> 
#> $tags
#> [1] "a" "b"
#> 
```
