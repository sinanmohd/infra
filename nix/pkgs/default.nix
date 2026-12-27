{
  pkgs,
  nixpak,
  nix-kube-generators,
  nix2container,
  libSinan,
}:
pkgs.lib.makeScope pkgs.newScope (self: {
  inherit nixpak nix-kube-generators libSinan;
  inherit (nix2container.packages.${pkgs.stdenv.hostPlatform.system}) nix2container;
  pkgsSinan = self;

  pins = self.callPackage ./com.sinanmohd.pins.nix { };
  nixpak-kube-agent = self.callPackage ./com.sinanmohd.nixpak-kube-agent { };
  argocd-tools = self.callPackage ./com.sinanmohd.argocd-tools.nix { };
  keycloakify-shadcn = self.callPackage ./com.sinanmohd.keycloakify-shadcn.nix { };
  tekton-logs = self.callPackage ./com.sinanmohd.tekton-logs { };

  nixpakEnv = self.callPackage ./build-support/nixpak/env.nix { };
  nixpakNamed = self.callPackage ./build-support/nixpak/named.nix { };
  nixpakWinch = self.callPackage ./build-support/nixpak/winch.nix { };
  ociImagePull = self.callPackage ./build-support/oci-image-pull.nix { };
  mkOciImage = self.callPackage ./build-support/oci-image.nix { };
  mkChartAddons = self.callPackage ./build-support/chart-addons.nix { };
  mkPinsFarm = self.callPackage ./build-support/pins-farm.nix { };
  mkCertsSync = self.callPackage ./build-support/certs-sync.nix { };
})
