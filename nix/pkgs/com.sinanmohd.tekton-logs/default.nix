{
  lib,
  buildGoModule,
  mkOciImage,
}:
let
  tekton-logs = buildGoModule {
    pname = "tekton-logs";
    version = "0.1.2";
    src = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [
        ./go.mod
        ./go.sum
        ./main.go
      ];
    };

    vendorHash = "sha256-nUZV+42tXE+FwmRgEoy3tT/q2TvQe9j0kYuBC1p4138=";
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
    entrypoint = [ "/bin/tekton-logs" ];
    user = "65532:65532";
  };
}
