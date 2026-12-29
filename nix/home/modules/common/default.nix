{
  config,
  pkgs,
  lib,
  inputsSinan,
  ...
}:
let
  username = config.global.userdata.name;
  wrap = inputsSinan.wrap.packages.${pkgs.stdenv.hostPlatform.system}.wrap;
  # NOTE: nixpak git can't see ~/.cache/nix/gitv3
  withRawGit =
    name: target:
    pkgs.writeShellScriptBin name ''
      export PATH="${lib.makeBinPath [ pkgs.git ]}:$PATH"
      exec ${target} "$@"
    '';
  nix = withRawGit "nix" (lib.getExe pkgs.nix);
  nixos-rebuild = withRawGit "nixos-rebuild" "/run/current-system/sw/bin/nixos-rebuild";
in
{
  imports = [
    ../../../global/modules/common

    ./modules/git.nix
    ./modules/tmux.nix
    ./modules/shell.nix
    ./modules/zsh.nix
    ./modules/xdgdirs.nix
    ./modules/mimeapps.nix
    ./modules/xdg_ninja.nix
    ./modules/ssh.nix
    ./modules/dev.nix
    ./modules/neovim
    ./modules/yazi
    ./modules/btop.nix
    ./modules/font.nix
  ];

  programs.home-manager.enable = true;

  nix = {
    package = lib.mkForce pkgs.nix;
    settings = {
      bash-prompt-prefix = "";
    };
  };

  home = {
    inherit username;
    stateVersion = "26.05";
    homeDirectory = "/home/${config.home.username}";

    packages = with pkgs; [
      nix
      nixos-rebuild
      unzip
      curl
      file
      ps_mem
      jq

      dig
      tcpdump
      mtr
      geoipWithDatabase
      wrap
    ];
  };
}
