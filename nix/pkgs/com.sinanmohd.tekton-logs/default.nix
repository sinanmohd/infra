{
  lib,
  buildGoModule,
  mkOciImage,
}:
let
  tekton-logs = buildGoModule {
    pname = "tekton-logs";
    version = "0.1.0";
    src = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [
        ./go.mod
        ./go.sum
        ./main.go
      ];
    };

    vendorHash = "sha256-PNBcbXRmLWu2bidvgdXxmypdf8jfcL5rN2suitLjzJg=";
    env.CGO_ENABLED = 0;
    ldflags = [ "-s" ];

    meta.mainProgram = "tekton-logs";
  };
in
mkOciImage {
  name = "tekton-logs";
  inherit (tekton-logs) version;
  tagCommitTime = false;
  root = tekton-logs;
  config = {
    entrypoint = [ (lib.getExe tekton-logs) ];
    user = "65532:65532";
  };
}
