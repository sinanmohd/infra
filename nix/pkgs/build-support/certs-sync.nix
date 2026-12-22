{ callPackage }:

/**
  Build the `certs-sync` script, which creates the root and leaf certs
  every host declares with `sinan.certToolkit` that do not exist yet and
  encrypts their keys with sops. Existing certs are kept, only the
  recipients of their keys are synced, and certs no host declares
  anymore are deleted from the cert dirs. It runs from the top of the
  git repo it is started in
  and takes the recipients from the `.sops.yaml` there, so another flake
  importing `nixosModules.k8s` can create its certs in its own repo.

  # Inputs

  `args`

  : An attribute set containing:

    `nixosConfigurations`

    : NixOS systems to collect the certs from, systems without the cert
      toolkit are skipped

  # Type

  ```
  mkCertsSync :: { nixosConfigurations :: { [String] :: AttrSet }; } -> Derivation
  ```

  # Examples
  :::{.example}
  ## `mkCertsSync` usage example

  ```nix
  # in the outputs of another flake
  apps.x86_64-linux.certs-sync = {
    type = "app";
    program = lib.getExe (
      pkgs.callPackage "${sinan}/nix/pkgs/build-support/certs-sync.nix" { } {
        inherit (self) nixosConfigurations;
      }
    );
  };
  ```

  :::
*/
{ nixosConfigurations }:
callPackage ../../os/modules/k8s/modules/cert-toolkit/sync.nix {
  inherit nixosConfigurations;
}
