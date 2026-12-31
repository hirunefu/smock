// `lookup_failure`, given the errors themselves: no test can have the
// system refuse the lookup in `/proc/self/fd`.

///|
test "lookup_failure says that a file that is not found may have been removed, gives the system's reason for any other error, and names no number of an open file" {
  // Source: lookup_failure's doc comment, "this gives the system's reason
  // without the path that was looked up, which names the number of the
  // open file." The numbers are those of ENOENT and EACCES.
  let not_found : Int32 = 2
  let refused : Int32 = 13
  let words = (errno, fd) => {
    let context = "@fs.realpath(): \"/proc/self/fd/\{fd}\""
    lookup_failure(@os_error.OSError(errno, context~))
  }
  inspect(
    (
      $|\{words(not_found, 7)}
      $|\{words(refused, 7)}
      $|the same for another number: \{words(refused, 7) == words(refused, 8)}
    ),
    content=(
      #|smock cannot tell where it is: it may have been removed since it was opened
      #|smock cannot tell where it is: OSError("/proc/self/fd: Permission denied")
      #|the same for another number: true
    ),
  )
}
