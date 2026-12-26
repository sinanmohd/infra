{
  lib,
  linkFarm,
}:

/**
  Link every pin into one derivation, with each pin also as an attribute of
  it, so nix-fix-hash can be pointed at a single one, like
  `.#pins.ciliumChart`.

  An image has a hash per architecture, and the images of a chart are grouped
  in a set. Both become a farm of their own, so all their hashes are refreshed
  together.

  # Inputs

  `pins`

  : The pins of `../com.sinanmohd.pins.nix`: charts, files, images and sets of images

  # Type

  ```
  mkPinsFarm :: AttrSet -> Derivation
  ```
*/
pins:
let
  linkPin =
    name: pin:
    if pin ? archs then
      linkFarm name pin.archs
    else if lib.isDerivation pin then
      pin
    else
      linkFarm name (lib.mapAttrs linkPin pin);

  # NOTE: callPackage adds override functions to the set
  linked = lib.mapAttrs linkPin (lib.filterAttrs (_: pin: !lib.isFunction pin) pins);
in
linkFarm "pins" linked // linked
