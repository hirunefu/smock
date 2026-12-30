// smock serve's two lists of its settings.

///|
test "serve: every setting its help lists is read, once" {
  // serve_settings gives the flags and serve_settings_as_read what is made
  // of them: a setting that only the first held would be taken and ignored.
  let sorted = (rows : Array[Setting]) => {
    let names = rows.map(row => row.name)
    names.sort()
    names
  }
  assert_eq(sorted(serve_settings_as_read), sorted(serve_settings))
}
