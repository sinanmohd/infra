{
  pkgs,
  ...
}:
{
  programs = {
    zsh = {
      enable = true;
      defaultKeymap = "viins";

      history = {
        size = 100000;
        save = 100000;
        ignoreAllDups = true;
      };

      autosuggestion = {
        enable = true;
        strategy = [
          "history"
          "completion"
        ];
      };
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
        POWERLEVEL9K_TIME_ICON=$'\uE385'

        # NOTE: nix develop always shows impure by default
        POWERLEVEL9K_NIX_SHELL_CONTENT_EXPANSION=
        POWERLEVEL9K_NIX_SHELL_ICON=$'\uF313 '

        __right_segments=(''${POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS:#newline} time)
        POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(
          $__right_segments
          newline
          $__right_segments
        )
        unset __right_segments
        p10k-on-pre-prompt() {
          if [[ "$PWD" == "$HOME" ]]; then
            p10k display 1=hide 2/right=show
          else
            p10k display 1=show 2/right=hide
          fi
        }
      '';
    };

    fzf.enable = true;
    nix-your-shell.enable = true;
  };
}
