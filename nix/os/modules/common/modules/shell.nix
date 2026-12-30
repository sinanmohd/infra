{ config, pkgs, ... }:
let
  user = config.global.userdata.name;
in
{
  environment = {
    systemPackages = with pkgs; [ vim ];

    variables = {
      EDITOR = "vim";
      VISUAL = "vim";
    };
  };

  users.users = {
    ${user}.shell = pkgs.zsh;
    root.shell = pkgs.zsh;
  };
  home-manager.users.root = {
    imports = [ ../../../../home/modules/common/modules/zsh.nix ];
    home.stateVersion = "26.05";
  };

  programs.zsh = {
    enable = true;
    # NOTE: home manager sets up both, do not do it twice
    enableGlobalCompInit = false;
    promptInit = "";
    # NOTE: without root loads the user's zshrc and write to user's history
    shellInit = ''
      if [ "$UID" -eq 0 ]; then
        unset ZDOTDIR
      fi
    '';
  };

  programs.bash.promptInit = ''
    if [ "$UID" -ne 0 ]; then
        PROMPT_COLOR="1;32m"
    else
        PROMPT_COLOR="1;31m"
    fi

    PS1="\[\033[$PROMPT_COLOR\][\[\e]0;\u@\h: \w\a\]\u@\h:\w]\\$\[\033[0m\] "
  '';
}
