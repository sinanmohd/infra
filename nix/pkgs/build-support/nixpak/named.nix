{
  callPackage,
  runCommandLocal,
  nixpak,
}:

/**
  Path to the nixpak launcher under the name of the wrapped program. A
  nixpak script is a `#!launcher` script, so its process would be named
  "launcher" in tmux and ps. The kernel names a process after the file
  it was exec'd as, so the launcher is run through a symlink.

  # Inputs

  `args`

  : An attribute set containing:

    `pkg_raw`

    : The wrapped package, named after its `meta.mainProgram`

  # Type

  ```
  nixpakNamed :: { pkg_raw :: Derivation; } -> String
  ```

  # Examples
  :::{.example}
  ## `nixpakNamed` usage example

  ```nix
  nixpakNamed { pkg_raw = pkgs.git; }
  => "/nix/store/...-nixpak-named-git/bin/git"
  ```

  :::
*/
{ pkg_raw }:
let
  name = pkg_raw.meta.mainProgram or pkg_raw.name;
  launcher = callPackage "${nixpak}/launcher" { };
in
"${
  runCommandLocal "nixpak-named-${name}" { } ''
    mkdir -p $out/bin
    ln -s ${launcher}/bin/launcher $out/bin/${name}
  ''
}/bin/${name}"
