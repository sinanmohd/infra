{
  config,
  lib,
  ...
}:
let
  domain = config.global.userdata.domain;
in
{
  nixpkgs.config.allowUnfreePredicate =
    pkg:
    builtins.elem (lib.getName pkg) [
      "nvidia-x11"
      "nvidia-settings"
      "slack"
    ];

  system.autoUpgrade = {
    enable = true;
    flake = lib.mkDefault "git+https://github.com/sinanmohd/infra?ref=master";
    dates = "04:00";
    randomizedDelaySec = "45min";
  };

  nix = {
    daemonCPUSchedPolicy = "idle";
    daemonIOSchedClass = "idle";

    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 16d";
    };

    settings = {
      auto-optimise-store = true;
      use-xdg-base-directories = true;

      experimental-features = [
        "flakes"
        "nix-command"
      ];

      substituters = [
        "https://nix-community.cachix.org"
        "https://cache.${domain}"
      ];
      trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        "cache.${domain}-1:MYLIatH24Fwo5Z8tbA7Rd1hBWmw9UsQ0bk8/33Q1NYM="
      ];
    };
  };
}
