{
  coreutils,
  gh,
  jq,
  writeShellApplication,
}:
writeShellApplication {
  name = "mkpr";
  meta.description = "Open an auto merging PR from a json an agent prepared";
  runtimeInputs = [
    coreutils
    gh
    jq
  ];
  text = builtins.readFile ./mkpr.sh;
}
