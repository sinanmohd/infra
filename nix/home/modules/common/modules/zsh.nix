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

      source ${pkgs.gitstatus}/share/gitstatus/gitstatus.prompt.zsh
    '';
  };

  programs.fzf.enable = true;
}
