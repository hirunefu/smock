// `DirReader::stays_inside` when the real path of the body-file
// subdirectory is `/`. Through `read`, only a body-file subdirectory that
// is a symlink to `/` gets there, and the walk would then read every file
// of the system, so the check is tried with paths alone.

///|
test "stays_inside counts every absolute path as inside the root directory, and reports nothing" {
  // Sources: stays_inside's doc comment, "Whether `real`, the real path of
  // `relative`, is `inside` or within it, `inside` being the real path of
  // the body-file subdirectory `base`. Reports `relative` when it is
  // not.", and read's doc comment, "Symlinks are followed while they stay
  // inside it: a file or a directory that one leads outside is a
  // problem." Every absolute path is `/` or within it, so with `inside`
  // being `/`, `/srv` and `/` itself stay inside, and nothing is reported.
  let reader : DirReader = { root: "defs", diagnostics: [], stamp: None, }
  inspect(
    (
      $|files/srv: \{reader.stays_inside("files/srv", real="/srv", inside="/", base="files")}
      $|files: \{reader.stays_inside("files", real="/", inside="/", base="files")}
      $|problems: \{reader.diagnostics.length()}
    ),
    content=(
      #|files/srv: true
      #|files: true
      #|problems: 0
    ),
  )
}
