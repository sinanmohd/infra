{ pkgs, ... }:
{
  services.gnome-keyring = {
    enable = true;
    components = [ "secrets" ];
  };

  dbus.packages = [ pkgs.gcr_3 ];
}
