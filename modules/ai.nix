let
  # Shared between homelab's llama-server and the Qwen Code client
  subdomain = "ai";
  port = 11435; # not llama-cpp's default 8080: that is sabnzbd's nixflix default
  # Model id the server reports and clients send. Qwen Code applies its
  # built-in Qwen handling only to ids starting with "qwen".
  model = "qwen4-35b-a3b";
  # Server KV cache size and the client's compaction budget must agree:
  # Qwen Code auto-compacts at 85% of it and can't ask the server.
  contextSize = 131072;
  # Server checks it, clients send it
  apiKeySecret = "llama-cpp/api-key";

  # Base instructions for every coding agent (Claude Code, Qwen Code)
  instructions = ''
    Never make a suggestion without first researching it, explaining your
    reasoning in depth (not just "it is because of this", but "it is because
    of this because..."), and citing the exact source that gave you this
    impression. If you cannot find research to substantiate your suggestion,
    DO NOT suggest it.

    Always use `jq` when parsing JSON from the command line. Do not use python to parse JSON from the commandline.

    If you make a change that you suspect will fix and issue or bug, and it doesn't work, you need to
    revert that change before moving on to the next idea for a fix. In short, you should always be
    reverting things that don't work the way you expected to avoid leaving dead code around.

    Never commit anything ever.
    Never make writes/edits on GitHub unless I ask you to.
    Never perform rebuilds of any hosts.
    Never read secrets of any kind.

    Fetch GitHub content using the GH CLI, which is already logged in, will provide more recent info, and will avoid certain rate limits.
  '';
in
{
  nixpkgs.config.allowUnfreePackages = [ "claude-code" ];

  # Self-hosted model: llama.cpp's llama-server (OpenAI- and
  # Anthropic-compatible API) behind nginx
  flake.modules.nixos.homelab =
    { config, pkgs, ... }:
    {
      sops.secrets.${apiKeySecret} = { };

      # The service runs as a DynamicUser, which can't own the sops secret;
      # systemd copies it into the service's credentials directory instead.
      systemd.services.llama-cpp.serviceConfig.LoadCredential = [
        "api-key:${config.sops.secrets.${apiKeySecret}.path}"
      ];

      services.llama-cpp = {
        enable = true;
        # ROCm detects the RX 6950 XT as gfx1030, which is in nixpkgs'
        # default rocm gpuTargets; no override needed (tested 2026-12-22).
        package = pkgs.llama-cpp-rocm;

        # Settings become `--flag value` (`true` becomes a bare `--flag`).
        # Values benchmarked on homelab, 2026-12-22, 6265-token prompt.
        settings = {
          # Every endpoint except /health requires this key
          # (`Authorization: Bearer <key>` or `x-api-key`). %d is systemd's
          # credentials directory, filled by LoadCredential above.
          api-key-file = "%d/api-key";
          # Only reachable through nginx below, which is tailnet-only via
          # the vps DNS record further down.
          host = "127.0.0.1";
          inherit port;

          # Qwen4-35B-A3B (Apache 2.0). Downloaded on first start into the
          # module's LLAMA_CACHE (/var/cache/llama-cpp).
          hf-repo = "unsloth/Qwen4-35B-A3B-GGUF:UD-Q3_K_XL";
          no-mmproj = true; # text only; skips the ~0.9GB vision projector
          alias = model;

          # The model supports 1M tokens; this is what fits in VRAM
          # alongside the expert cache below.
          ctx-size = contextSize;
          cache-type-k = "q8_0";
          cache-type-v = "q8_0";

          # 16GB-VRAM layout: dense weights on the GPU, all MoE experts in
          # system RAM with a GPU cache of hot experts. Explicit because
          # --fit aborts once override-tensor is set.
          n-gpu-layers = 99;
          cpu-moe = true;
          moe-cache-mib = 8192; # 4096 -> 8192: 27.4 -> 46.9 t/s generation
          moe-cache-cpu-share = 0.9;
          # n-gram embedding stays on disk, read on demand
          override-tensor = "per_layer_token_embd=CPU";
          load-mode = "mmap";
          lazy-mode = "on";

          # Multi-token prediction with the model's own MTP layer:
          # 46.9 -> 66.8 t/s generation, 60-67% of drafts accepted.
          # With everything above, VRAM use is 14.9 of 16 GiB.
          spec-type = "draft-mtp";
          spec-draft-n-max = 2;

          # Unload the model and KV cache after 30 idle minutes to free the
          # VRAM; the next request reloads it. /health, /props, /models and
          # /metrics neither wake it nor reset the timer.
          sleep-idle-seconds = 1800;

          # Unsloth's Qwen4 thinking-mode sampling; min-p and
          # presence-penalty counter looping in small quants.
          temp = 1.0;
          top-p = 0.95;
          top-k = 20;
          min-p = 0.01;
          presence-penalty = 1.5;
        };
      };

      services.nginx.virtualHosts."${subdomain}.${config.system.ddns.domain}" = {
        forceSSL = true;
        useACMEHost = config.system.ddns.domain;

        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString port}";
          extraConfig = ''
            # stream tokens as they are generated instead of buffering
            proxy_buffering off;

            # long prompts (~714 t/s prompt processing) can exceed nginx's
            # 60s default before the first byte
            proxy_read_timeout 600s;
            proxy_send_timeout 600s;
          '';
        };
      };
    };

  # Tailnet-only DNS: vps runs headscale, which answers for the subdomain with
  # homelab's tailnet IP, so the API is unreachable from the public internet
  flake.modules.nixos.vps =
    { config, ... }:
    {
      services.headscale.settings.dns.extra_records = [
        {
          name = "${subdomain}.${config.system.ddns.domain}";
          type = "A";
          value = config.tailscale.ips.homelab;
        }
      ];
    };

  # Coding agents on every host: Claude Code (cloud) and Qwen Code (open
  # source, against homelab's llama-server)
  flake.modules.homeManager.base =
    {
      config,
      lib,
      osConfig,
      pkgs,
      ...
    }:
    let
      # System scope: overrides user and project settings, and Qwen Code never
      # writes back to it (/model persists to ~/.qwen/settings.json instead).
      settings = pkgs.writeText "qwen-code-settings.json" (
        builtins.toJSON {
          modelProviders.openai = [
            {
              id = model;
              name = "Qwen4 35B-A3B (homelab)";
              baseUrl = "https://${subdomain}.${osConfig.system.ddns.domain}/v1";
              envKey = "QWEN_LOCAL_API_KEY";
              generationConfig = {
                contextWindowSize = contextSize;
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
      sops.secrets.${apiKeySecret} = { };

      home.packages = [
        pkgs.claude-code
        (pkgs.writeShellApplication {
          name = "qwen";
          text = ''
            export QWEN_CODE_SYSTEM_SETTINGS_PATH=${settings}
            # read at runtime so the key never lands in the nix store
            QWEN_LOCAL_API_KEY="$(cat ${config.sops.secrets.${apiKeySecret}.path})"
            export QWEN_LOCAL_API_KEY
            # on by default; sends events to an Alibaba Cloud endpoint
            export QWEN_USAGE_STATISTICS_ENABLED=false
            exec ${lib.getExe pkgs.qwen-code} "$@"
          '';
        })
      ];

      home.file.".claude/CLAUDE.md".text = instructions;
      home.file.".qwen/QWEN.md".text = instructions;
    };
}
