{
  flake.modules.nixos.homelab =
    { config, pkgs, ... }:
    let
      inherit (config.services.llama-cpp.settings) port;
    in
    {
      # Shared with the laptop's Qwen Code wrapper (qwen-code.nix)
      sops.secrets."llama-cpp/api-key" = { };

      # The service runs as a DynamicUser, which can't own the sops secret;
      # systemd copies it into the service's credentials directory instead.
      systemd.services.llama-cpp.serviceConfig.LoadCredential = [
        "api-key:${config.sops.secrets."llama-cpp/api-key".path}"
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
          # the headscale extra_record.
          host = "127.0.0.1";
          # Not the module default 8080: that is sabnzbd's nixflix default.
          port = 11435;

          # Qwen4-35B-A3B (Apache 2.0). Downloaded on first start into the
          # module's LLAMA_CACHE (/var/cache/llama-cpp).
          hf-repo = "unsloth/Qwen4-35B-A3B-GGUF:UD-Q3_K_XL";
          no-mmproj = true; # text only; skips the ~0.9GB vision projector
          # Model id clients send. Qwen Code applies its built-in Qwen
          # handling only to ids starting with "qwen".
          alias = "qwen4-35b-a3b";

          ctx-size = 131072;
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

      services.nginx.virtualHosts."ai.${config.system.ddns.domain}" = {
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
}
