{
  # Qwen Code (open source) against homelab's llama-server (OpenAI-compatible API)
  flake.modules.homeManager.base =
    {
      config,
      lib,
      osConfig,
      pkgs,
      ...
    }:
    let
      model = "qwen4-35b-a3b"; # homelab's services.llama-cpp.settings.alias

      # System scope: overrides user and project settings, and Qwen Code never
      # writes back to it (/model persists to ~/.qwen/settings.json instead).
      settings = pkgs.writeText "qwen-code-settings.json" (
        builtins.toJSON {
          modelProviders.openai = [
            {
              id = model;
              name = "Qwen4 35B-A3B (homelab)";
              baseUrl = "https://ai.${osConfig.system.ddns.domain}/v1";
              envKey = "QWEN_LOCAL_API_KEY";
              generationConfig = {
                # must match homelab's ctx-size; Qwen Code auto-compacts at 85%
                contextWindowSize = 131072;
                # long prompts process at ~714 t/s
                timeout = 300000;
                streamIdleTimeoutMs = 600000;
                maxRetries = 1;
              };
            }
          ];
          security.auth.selectedType = "openai";
          model.name = model;
          privacy.usageStatisticsEnabled = false;
          tools = {
            # ask before edits and shell commands; the default `auto` runs an
            # extra classifier request on the local model for every action
            approvalMode = "default";
            # built-in search only works with DashScope/Qwen subscriptions
            webSearch.enabled = false;
          };
        }
      );
    in
    {
      # Same secret homelab's llama-server checks (llama-cpp.nix)
      sops.secrets."llama-cpp/api-key" = { };

      home.packages = [
        (pkgs.writeShellApplication {
          name = "qwen";
          text = ''
            export QWEN_CODE_SYSTEM_SETTINGS_PATH=${settings}
            # read at runtime so the key never lands in the nix store
            QWEN_LOCAL_API_KEY="$(cat ${config.sops.secrets."llama-cpp/api-key".path})"
            export QWEN_LOCAL_API_KEY
            # on by default; sends events to an Alibaba Cloud endpoint
            export QWEN_USAGE_STATISTICS_ENABLED=false
            exec ${lib.getExe pkgs.qwen-code} "$@"
          '';
        })
      ];

      # Same base instructions as Claude Code, declared once in claude.nix
      home.file.".qwen/QWEN.md".text = config.home.file.".claude/CLAUDE.md".text;
    };
}
