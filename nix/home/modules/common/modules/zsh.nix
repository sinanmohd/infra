{
  pkgs,
  ...
}:
{
  programs.zsh = {
    enable = true;
    defaultKeymap = "viins";

    history = {
      size = 100000;
      save = 100000;
      ignoreAllDups = true;
    };

    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

    initContent = ''
      zstyle ':completion:*' menu select
      zstyle ':completion:*' list-colors "''${(s.:.)LS_COLORS}"
      zstyle ':completion:*' group-name ""
      zstyle ':completion:*:descriptions' format '%F{yellow}%d%f'

      source ${pkgs.zsh-powerlevel10k}/share/zsh-powerlevel10k/powerlevel10k.zsh-theme
      source ${pkgs.zsh-powerlevel10k}/share/zsh-powerlevel10k/config/p10k-lean.zsh

      POWERLEVEL9K_MODE=nerdfont-v3
      POWERLEVEL9K_PROMPT_ADD_NEWLINE=false
      POWERLEVEL9K_VCS_GIT_ICON=$'\uE725'
      # NOTE: smaller dir icons
      POWERLEVEL9K_HOME_ICON=$'\UF10B5'
      POWERLEVEL9K_HOME_SUB_ICON=$'\UF0770'
      POWERLEVEL9K_FOLDER_ICON=$'\UF024B'
      POWERLEVEL9K_ETC_ICON=$'\UF107F'
      POWERLEVEL9K_LOCK_ICON=$'\UF0250'

      # NOTE: blank line after a command instead of before the prompt
      __blank_line_preexec() {
        if [[ "$1" != clear ]]; then
          __blank_line=1
        fi
      }
      __blank_line_precmd() {
        if [[ -n "$__blank_line" ]]; then
          print
        fi
        __blank_line=
      }
      autoload -Uz add-zsh-hook
      add-zsh-hook preexec __blank_line_preexec
      add-zsh-hook precmd __blank_line_precmd
    '';
  };

  programs.fzf.enable = true;
}
