{
  nixpkgs.overlays = [
    (final: _prev: {
      livesync-cli = final.callPackage (
        {
          lib,
          buildNpmPackage,
          fetchFromGitHub,
          makeWrapper,
          nodejs,
          python3,
          version ? "1.0.57",
          hash ? "sha256-i56JekAdC6Kldz3O5iz7281LLc8xvQZTzfcwMvjfHj0=",
          npmDepsHash ? "sha256-v8ubgF4AXPn/zIYnMoDzG2ZvYyYxiNHPGrBiutp0POg=",
        }:
        buildNpmPackage {
          pname = "livesync-cli";
          inherit version npmDepsHash nodejs;

          src = fetchFromGitHub {
            owner = "vrtmrz";
            repo = "obsidian-livesync";
            rev = version;
            inherit hash;
          };

          npmWorkspace = "src/apps/cli";

          # leveldown builds its native addon with node-gyp when no prebuild fits.
          nativeBuildInputs = [
            makeWrapper
            python3
          ];

          # dist/index.cjs keeps its dependencies external. They live in both the
          # root and the workspace's own node_modules, so keep the repo layout.
          installPhase = ''
            runHook preInstall

            npm prune --omit=dev --no-audit --no-fund
            lib=$out/lib/livesync-cli
            mkdir -p $lib/src/apps/cli
            cp -r node_modules $lib/
            cp -r src/apps/cli/{dist,node_modules,package.json} $lib/src/apps/cli/
            # Drop workspace links to the other apps, which aren't installed.
            find $lib/node_modules -maxdepth 1 -xtype l -delete
            makeWrapper ${lib.getExe nodejs} $out/bin/livesync-cli \
              --add-flags $lib/src/apps/cli/dist/index.cjs

            runHook postInstall
          '';

          meta = {
            description = "Headless Self-hosted LiveSync client";
            homepage = "https://github.com/vrtmrz/obsidian-livesync/tree/main/src/apps/cli";
            license = lib.licenses.mit;
            mainProgram = "livesync-cli";
          };
        }
      ) { };
    })
  ];
}
