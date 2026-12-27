{
  stdenvNoCC,
  writeShellScriptBin,
  jdk_headless,
  nodejs,
  pnpm_12,
  pnpmConfigHook,
  mkOciImage,
  pins,
}:
let
  inherit (pins) keycloakify;
  inherit (pins.keycloakifyEditor) src pnpmDeps;

  # HACK: keycloakify packs the jar with maven, which downloads its plugins.
  # The project has no code or dependencies, so pack the resources directly
  mvn = writeShellScriptBin "mvn" ''
    set -e

    if [ "$1" = --version ]; then
      echo "Apache Maven"
      exit 0
    fi

    if grep --quiet '<dependency>' pom.xml; then
      echo "mvn: the theme needs a real maven, it has dependencies" >&2
      exit 1
    fi

    field() {
      sed --quiet "s|^\s*<$1>\(.*\)</$1>$|\1|p" pom.xml | head --lines 1
    }

    jar=$PWD/target/$(field artifactId)-$(field version).jar
    mkdir --parents target
    cd src/main/resources
    find . -type f -printf '%P\n' | LC_ALL=C sort > "$TMPDIR/jar-files"
    ${jdk_headless}/bin/jar --create --file "$jar" \
      --date 1980-01-01T00:00:02Z "@$TMPDIR/jar-files"
  '';

  theme = stdenvNoCC.mkDerivation {
    pname = "keycloakify-shadcn";
    version = "${src.version}-${keycloakify.version}";
    inherit src pnpmDeps;
    pnpmWorkspaces = [ "@keycloakify-editor/shadcn-theme" ];

    nativeBuildInputs = [
      mvn
      nodejs
      pnpm_12
      pnpmConfigHook
    ];

    # NOTE: keycloakify is bumped on its own, ahead of the lock file
    preBuild = ''
      keycloakify=$(realpath packages/shadcn-theme/node_modules/keycloakify)
      rm --recursive "$keycloakify"
      mkdir "$keycloakify"
      tar --extract --file ${keycloakify} --strip-components 1 \
        --directory "$keycloakify"
      chmod +x "$keycloakify/bin/main.js"
      patchShebangs "$keycloakify/bin/main.js"
    '';

    buildPhase = ''
      runHook preBuild
      pnpm --filter @keycloakify-editor/shadcn-theme run sync-extensions
      pnpm --filter @keycloakify-editor/shadcn-theme run build-keycloak-theme
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      install -D --mode 644 --target-directory $out \
        packages/shadcn-theme/dist_keycloak/shadcn-theme.jar
      runHook postInstall
    '';
  };
in
mkOciImage {
  name = "keycloakify-shadcn";
  inherit (theme) version;
  root = theme;
}
