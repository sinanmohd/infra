{ buildEnv }:

/**
  Join a nixpak wrapper with the /share, man and doc of the package it
  wraps, so its bash completion, desktop entries and man pages are kept.

  # Inputs

  `args`

  : An attribute set containing:

    `pkg_raw`

    : The wrapped package, its pname, version and meta are reused

    `pkg_nixpak`

    : The wrapper providing /bin

  # Type

  ```
  nixpakEnv :: { pkg_raw :: Derivation; pkg_nixpak :: Derivation; } -> Derivation
  ```

  # Examples
  :::{.example}
  ## `nixpakEnv` usage example

  ```nix
  nixpakEnv {
    pkg_raw = pkgs.git;
    pkg_nixpak = pkgs.writeShellScriptBin "git" "...";
  }
  ```

  :::
*/
{
  pkg_raw,
  pkg_nixpak,
}:
buildEnv {
  inherit (pkg_raw)
    pname
    version
    meta
    ;
  paths = [
    (buildEnv {
      name = "${pkg_raw.pname}-share";
      paths = [
        pkg_raw
      ];
      pathsToLink = [
        "/share"
      ];
      extraOutputsToInstall = [
        "man"
        "doc"
      ];
    })
    pkg_nixpak
  ];
  pathsToLink = [
    "/share"
    "/bin"
  ];
  extraOutputsToInstall = [
    "man"
    "doc"
  ];
}
