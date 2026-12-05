{
  config,
  pkgs,
  ...
}:
{
  home.packages = with pkgs; [
    libnotify
    (mpv.override {
      scripts = with mpvScripts; [
        mpris
        modernx
        thumbfast
        visualizer
        autosubsync-mpv
        quack
      ];
    })
  ];

  programs.wallust.settings.templates.mpv = {
    template = pkgs.writeText "mpv.conf" ''
      # modernx
      osc = no
      border = no

      hwdec=auto-safe
      cache
      audio-channels=auto-safe
      # NOTE: muted colors ?
      # vo=dmabuf-wayland

      slang=en
      alang=en
      subs-fallback=yes
      subs-with-matching-audio=yes
      save-position-on-quit
      keepaspect-window=no
      ytdl-format="bestvideo[height<=2400]+bestaudio/best"

      sub-border-size=1
      osd-border-size=1

      sub-color='{{foreground}}'
      sub-outline-color='{{background}}'
      osd-color='{{foreground}}'
      osd-outline-color='{{background}}'

      screenshot-directory=${config.xdg.userDirs.pictures}/ss
      watch-later-directory=${config.xdg.dataHome}/mpv/watch_later
      sub-file-paths=${config.xdg.dataHome}/mpv/subs

      [extension.gif]
      loop-file=inf

      #[HDR]
      #profile-cond=p["video-params/gamma"] == "pq"
      #profile-restore=copy
      #gamut-mapping-mode=auto
      #hdr-compute-peak=yes
    '';
    target = "${config.xdg.configHome}/mpv/mpv.conf";
  };

  # NOTE: modernx: hide x button on fullscreen
  xdg.configFile."mpv/script-opts/osc.conf".text = ''
    windowcontrols=no
  '';
}
