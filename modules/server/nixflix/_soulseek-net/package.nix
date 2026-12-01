# Soulseek.NET 10.0.2 (the version slskd 0.26.2 ships) with fixes for the client getting
# stuck in "Disconnecting" forever, which stops slskd from ever reconnecting.
{
  buildDotnetModule,
  dotnetCorePackages,
  fetchFromGitHub,
  fetchpatch,
}:
buildDotnetModule rec {
  pname = "soulseek-net";
  version = "10.0.2";

  src = fetchFromGitHub {
    owner = "jpdillingham";
    repo = "Soulseek.NET";
    tag = version;
    hash = "sha256-YFIfaJzsiMLLxdKJ7C7A7KVTraHqWLFIL4zdJRX3L/s=";
  };

  patches = [
    # https://github.com/jpdillingham/Soulseek.NET/issues/937: a second Connection.Disconnect()
    # throws from SetResult/SetException. Merged upstream, unreleased as of 10.0.2.
    (fetchpatch {
      url = "https://github.com/jpdillingham/Soulseek.NET/commit/fbf9f8f75d9242c468af8b78732423bccc03fe75.patch";
      hash = "sha256-jSHh3Kb+9pCQ8RCUKu3Pl0xRLm0UsE13N72GKGuJT/4=";
    })
    # Always reach Disconnected even if a teardown step throws.
    ./disconnect-finally.patch
  ];

  projectFile = "src/Soulseek.csproj";
  nugetDeps = ./deps.json;
  dotnet-sdk = dotnetCorePackages.sdk_10_0;

  dotnetFlags = [
    "-p:GeneratePackageOnBuild=false"
    "-p:ContinuousIntegrationBuild=false"
  ];
  dotnetBuildFlags = [
    "-f"
    "netstandard2.1"
  ];

  installPhase = ''
    runHook preInstall
    install -Dm644 src/bin/Release/netstandard2.1/*/Soulseek.dll $out/lib/Soulseek.dll
    runHook postInstall
  '';
}
