{
  nixpkgs.config.allowUnfreePackages = [ "claude-code" ];

  # Claude Code on homelab's Ollama (its Anthropic-compatible API); plain `claude` stays on Anthropic
  flake.modules.homeManager.laptop =
    { osConfig, pkgs, ... }:
    let
      model = "qwen3-coder:30b"; # one of homelab's services.ollama.loadModels
    in
    {
      home.packages = [
        (pkgs.writeShellApplication {
          name = "claude-local";
          runtimeInputs = [ pkgs.claude-code ];
          text = ''
            export ANTHROPIC_BASE_URL=https://ai.${osConfig.system.ddns.domain}
            # Ollama has no auth; the tailnet restricts access
            export ANTHROPIC_AUTH_TOKEN=ollama
            export ANTHROPIC_API_KEY=""
            # aliases (haiku for background tasks, subagents) resolve to the local model too
            export ANTHROPIC_DEFAULT_OPUS_MODEL=${model}
            export ANTHROPIC_DEFAULT_SONNET_MODEL=${model}
            export ANTHROPIC_DEFAULT_HAIKU_MODEL=${model}
            export ANTHROPIC_DEFAULT_FABLE_MODEL=${model}
            exec claude --model ${model} "$@"
          '';
        })
      ];
    };

  flake.modules.homeManager.base = { pkgs, ... }: {
    home.packages = [ pkgs.claude-code ];

    home.file.".claude/CLAUDE.md".text = ''
      Never make a suggestion without first researching it, explaining your
      reasoning in depth (not just "it is because of this", but "it is because
      of this because..."), and citing the exact source that gave you this
      impression. If you cannot find research to substantiate your suggestion,
      DO NOT suggest it.

      Always use `jq` when parsing JSON from the command line. Do not use python to parse JSON from the commanline.

      If you make a change that you suspect will fix and issue or bug, and it doesn't work, you need to
      revert that change before moving on to the next idea for a fix. In short, you should always be
      reverting thing that don't work the way you expected to avoid leaving dead code around.
    '';
  };
}
