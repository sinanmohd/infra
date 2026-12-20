{
  lib,
  ...
}:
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
        # "https://nixbin.sinanmohd.com"
        "https://nix-community.cachix.org"
      ];
      trusted-public-keys = [
        # "nixbin.sinanmohd.com:dXV3KDPVrm+cGJ2M1ZmTeQJqFGaEapqiVoWHgYDh03k="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };
  };
}
