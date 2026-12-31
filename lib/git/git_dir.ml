let args git_dir =
  [
    "-C";
    Path.to_string git_dir;
    Format.asprintf "--git-dir=%a" Path.pp git_dir;
    "--bare";
  ]
