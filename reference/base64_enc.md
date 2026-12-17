# Encode and decode base64

Convert binary data to base64 text and back, with the rules of
[`jsonlite::base64_enc()`](https://rdrr.io/pkg/jsonlite/man/base64.html)
and its relatives, so that the results are the same. These functions
need no JSON code and work on every build of glazelite, also where
[`glazelite_available()`](https://ninohardt.github.io/glazelite/reference/glazelite_available.md)
is `FALSE`.

## Usage

``` r
base64_enc(input)

base64_dec(input)

base64url_enc(input)

base64url_dec(input)
```

## Arguments

- input:

  A raw vector or a character vector. The elements of a character vector
  are joined with newlines, and its bytes are encoded or decoded as they
  are, without a change of encoding. For the encoders, `NULL` gives
  `NA`. The decoders read a raw vector as the text its bytes spell;
  jsonlite's `base64url_dec()` decodes the hexadecimal text of its first
  byte instead.

## Value

The encoders return a string, the decoders a raw vector.

## Details

`base64_enc()` starts a new line after every 72 characters, and so ends
the text with a newline when the input has a multiple of 54 bytes;
`base64url_enc()` uses the URL-safe alphabet (`-` and `_` in place of
`+` and `/`) and leaves out the padding (`=`), but keeps these line
breaks.

`base64_dec()` skips every character outside the base64 alphabet, such
as line breaks and spaces, but also `-` and `_`. The number of the
remaining characters must be a multiple of four. Each group of four
gives three bytes, and the padding of the last group shortens the
result. `base64url_dec()` first replaces `-` and `_` by `+` and `/`,
removes line breaks and adds the padding that the length of the text
calls for; it decodes only the first element of a character vector.

## Examples

``` r
base64_enc("Hello, world!")
#> [1] "SGVsbG8sIHdvcmxkIQ=="
rawToChar(base64_dec("SGVsbG8sIHdvcmxkIQ=="))
#> [1] "Hello, world!"
base64url_enc(as.raw(c(251, 255, 191)))
#> [1] "-_-_"
base64url_dec("-_-_")
#> [1] fb ff bf
```
