{
  # Tetragon eBPF runtime observability on every server, observe-only (no policy has a Sigkill
  # action). nixpkgs packages it but has no module, so this is the tarball install's systemd service
  # written out: https://tetragon.io/docs/installation/package/
  flake.modules.nixos.base-server =
    {
      lib,
      pkgs,
      utils,
      ...
    }:
    let
      package = pkgs.tetragon;
      yaml = pkgs.formats.yaml { };

      logDir = "/var/log/tetragon";
      exportFile = "${logDir}/tetragon.log";
      metricsAddr = "127.0.0.1:2112";

      tracingPolicy = name: spec: {
        apiVersion = "cilium.io/v1alpha1";
        kind = "TracingPolicy";
        metadata = { inherit name; };
        inherit spec;
      };

      # https://tetragon.io/docs/policy-library/observability/ ; upstream's egress.yaml has ${PODCIDR}
      # placeholders, so this is its kprobe with the tailnet and LAN as the exclusions
      egress = tracingPolicy "monitor-network-activity-outside-home" {
        kprobes = [
          {
            call = "tcp_connect";
            syscall = false;
            args = [
              {
                index = 0;
                type = "sock";
              }
            ];
            selectors = [
              {
                # qBittorrent and slskd dial thousands of internet peers by design; they were 99% of
                # this policy's events (~8 GB/day in Loki). Postfix so store-path hashes don't matter.
                matchBinaries = [
                  {
                    operator = "NotPostfix";
                    values = [
                      "/.qbittorrent-nox-wrapped"
                      "/lib/slskd/slskd"
                    ];
                  }
                ];
                matchArgs = [
                  {
                    index = 0;
                    operator = "NotDAddr";
                    values = [
                      "127.0.0.0/8"
                      "::1"
                      "100.64.0.0/10"
                      "fd7a:115c:a1e0::/48"
                      "192.168.0.0/16"
                    ];
                  }
                ];
              }
            ];
          }
        ];
      };

      # https://tetragon.io/docs/use-cases/filename-access/ ; paths are matched after symlinks resolve,
      # so only real files in /etc are listed (/etc/sudoers is a link into the store)
      sensitiveFiles = tracingPolicy "sensitive-files" {
        kprobes = [
          {
            call = "security_file_permission";
            syscall = false;
            return = true;
            args = [
              {
                index = 0;
                type = "file";
              }
              {
                index = 1;
                type = "int";
              }
            ];
            returnArg = {
              index = 0;
              type = "int";
            };
            selectors = [
              {
                matchArgs = [
                  {
                    index = 0;
                    operator = "Prefix";
                    values = [
                      "/etc/shadow"
                      "/etc/gshadow"
                      "/etc/ssh/ssh_host_"
                      "/root/.ssh/"
                    ];
                  }
                ];
              }
            ];
          }
        ];
      };

      # From the source the binary is built from, so they match its version
      library = "${package.src}/examples/policylibrary";
      policies = {
        "privileges-raise.yaml" = "${library}/privileges/privileges-raise.yaml";
        "modules.yaml" = "${library}/modules.yaml";
        "egress.yaml" = yaml.generate "egress.yaml" egress;
        "sensitive-files.yaml" = yaml.generate "sensitive-files.yaml" sensitiveFiles;
      };
    in
    {
      users.groups.tetragon = { };

      environment.systemPackages = [ package ];

      # Flags: https://tetragon.io/docs/reference/daemon-configuration/
      systemd.services.tetragon = {
        description = "Tetragon eBPF security observability";
        wantedBy = [ "multi-user.target" ];
        after = [ "local-fs.target" ];
        restartTriggers = lib.attrValues policies;
        serviceConfig = {
          ExecStart = utils.escapeSystemdExecArgs [
            (lib.getExe package)
            "--bpf-lib"
            "${package}/lib/tetragon/bpf/"
            "--tracing-policy-dir"
            "/etc/tetragon/tetragon.tp.d"
            "--server-address"
            "unix:///run/tetragon/tetragon.sock"
            "--export-filename"
            exportFile
            "--export-file-perm"
            "640"
            "--export-file-max-size-mb"
            "50"
            "--export-file-max-backups"
            "3"
            # exits double the event volume and carry nothing exec doesn't
            "--export-denylist"
            (builtins.toJSON { event_set = [ "PROCESS_EXIT" ]; })
            # needed for the setuid/capability fields privileges-raise reports
            "--enable-process-cred"
            "--metrics-server"
            metricsAddr
          ];
          Restart = "on-failure";
          # Root loads the BPF programs; the group lets Alloy read the 0640 export file
          Group = "tetragon";
          LogsDirectory = "tetragon";
          LogsDirectoryMode = "0750";
          RuntimeDirectory = "tetragon";
        };
      };

      systemd.services.alloy.serviceConfig.SupplementaryGroups = [ "tetragon" ];

      # Each line is {"<event kind>": {...}, "node_name": ..., "time": ...}; the kind is pulled with a
      # regex since JSON key order isn't something to rely on
      environment.etc =
        lib.mapAttrs' (
          name: source: lib.nameValuePair "tetragon/tetragon.tp.d/${name}" { inherit source; }
        ) policies
        // {
          "alloy/tetragon.alloy".text = ''
            local.file_match "tetragon" {
              path_targets = [{__path__ = "${exportFile}"}]
            }

            loki.source.file "tetragon" {
              targets    = local.file_match.tetragon.targets
              forward_to = [loki.process.tetragon.receiver]
            }

            loki.process "tetragon" {
              forward_to = [loki.write.homelab.receiver]

              stage.regex {
                expression = "\"(?P<event>process_(?:exec|exit|kprobe|tracepoint|uprobe|lsm|loader))\":\\{"
              }

              stage.json {
                expressions = {
                  policy = "process_kprobe.policy_name",
                }
              }

              stage.labels {
                values = {
                  event  = "",
                  policy = "",
                }
              }

              stage.static_labels {
                values = {
                  job = "tetragon",
                }
              }
            }

            prometheus.scrape "tetragon" {
              targets    = [{__address__ = "${metricsAddr}", job = "tetragon"}]
              forward_to = [prometheus.remote_write.homelab.receiver]
            }
          '';
        };
    };
}
