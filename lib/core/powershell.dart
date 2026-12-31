/// [value] as a literal PowerShell string.
///
/// Doubles quotes, including the typographic ones PowerShell also accepts, so
/// folders like "Ivan's Tools" work.
String powerShellString(String value) => "'${value.replaceAllMapped(
      RegExp("['\u2018\u2019\u201A\u201B]"),
      (m) => '${m[0]}${m[0]}',
    )}'";
