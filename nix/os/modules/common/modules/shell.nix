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

  users.users.${user}.shell = pkgs.zsh;
  programs.zsh = {
    enable = true;
    # NOTE: home manager sets up both, do not do it twice
    enableGlobalCompInit = false;
    promptInit = "";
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
