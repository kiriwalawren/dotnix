{ config, lib, ... }:
let
  hostsWith =
    aspect:
    lib.attrNames (lib.filterAttrs (_: cfg: cfg.modules ? ${aspect}) config.configurations.nixos);

  # Always-on machines; the laptop also runs alloy (alloy.nix) but is often asleep or off
  servers = hostsWith "base-server";

  # Every machine shipping its journal via alloy that backs up with restic (backup.nix)
  backupHosts = lib.filter (
    host: config.flake.nixosConfigurations.${host}.config.system.backup.paths != [ ]
  ) (lib.unique (servers ++ hostsWith "alloy"));

  backupWindow = host: if lib.elem host servers then "26h" else "7d";

  topic = "alerts";
in
{
  ntfy.publishTopics = [ topic ];

  flake.modules.nixos.homelab =
    { config, ... }:
    let
      # Query (A) -> reduce to last value (B) -> threshold (C), the shape Grafana's own test data uses
      # (pkg/tests/api/alerting/test-data/hysteresis_rule.json)
      query = datasourceUid: model: {
        refId = "A";
        inherit datasourceUid;
        relativeTimeRange = {
          from = 600;
          to = 0;
        };
        model = model // {
          refId = "A";
        };
      };

      prometheus =
        expr:
        query "prometheus" {
          inherit expr;
          instant = true;
          range = false;
        };

      loki =
        expr:
        query "loki" {
          inherit expr;
          queryType = "instant";
        };

      rule =
        {
          uid,
          title,
          data,
          above,
          for,
          summary,
        }:
        {
          inherit uid title for;
          condition = "C";
          noDataState = "OK";
          execErrState = "Error";
          annotations = { inherit summary; };
          data = [
            data
            {
              refId = "B";
              datasourceUid = "__expr__";
              model = {
                refId = "B";
                type = "reduce";
                reducer = "last";
                expression = "A";
              };
            }
            {
              refId = "C";
              datasourceUid = "__expr__";
              model = {
                refId = "C";
                type = "threshold";
                expression = "B";
                conditions = [
                  {
                    evaluator = {
                      params = [ above ];
                      type = "gt";
                    };
                  }
                ];
              };
            }
          ];
        };

      filesystems = ''fstype!~"tmpfs|ramfs"'';

      # For rules that would misfire on a machine that sleeps, roams or runs a desktop
      onServers = ''host=~"${lib.concatStringsSep "|" servers}"'';
    in
    {
      services.grafana.provision.alerting = {
        contactPoints.settings = {
          apiVersion = 1;
          contactPoints = [
            {
              orgId = 1;
              name = "ntfy";
              receivers = [
                {
                  uid = "ntfy";
                  type = "webhook";
                  settings = {
                    # ntfy formats grafana webhooks itself (server/templates/grafana.yml)
                    url = "http://[::1]:${toString config.services.ntfy-sh.nginx.port}/${topic}?template=grafana";
                    httpMethod = "POST";
                    authorization_scheme = "Bearer";
                    authorization_credentials = "$__file{${config.sops.secrets."ntfy/homelab-token".path}}";
                  };
                }
              ];
            }
          ];
        };

        policies.settings = {
          apiVersion = 1;
          policies = [
            {
              orgId = 1;
              receiver = "ntfy";
              group_by = [
                "alertname"
                "host"
              ];
              repeat_interval = "12h";
            }
          ];
        };

        rules.settings = {
          apiVersion = 1;
          groups = [
            {
              orgId = 1;
              name = "homelab";
              folder = "Nix";
              interval = "1m";
              rules = [
                (rule {
                  uid = "disk-almost-full";
                  title = "Disk almost full";
                  # by device: homelab's /, /nix and /nix/store are the same filesystem
                  data = prometheus "max by (host, device) (1 - node_filesystem_avail_bytes{${filesystems}} / node_filesystem_size_bytes{${filesystems}})";
                  above = 0.9;
                  for = "10m";
                  summary = "{{ $labels.device }} on {{ $labels.host }} is over 90% full";
                })
                (rule {
                  # node-mixin NodeFilesystemSpaceFillingUp (warning): under 40% free and on track to
                  # run out within 24h at the last 6h's rate
                  uid = "disk-filling-up";
                  title = "Disk filling up";
                  data = prometheus "count by (host, device) ((node_filesystem_avail_bytes{${filesystems}} / node_filesystem_size_bytes{${filesystems}} * 100 < 40) and (predict_linear(node_filesystem_avail_bytes{${filesystems}}[6h], 24 * 3600) < 0) and (node_filesystem_readonly{${filesystems}} == 0))";
                  above = 0;
                  for = "1h";
                  summary = "{{ $labels.device }} on {{ $labels.host }} will run out of space within 24 hours at its current rate";
                })
                (rule {
                  # node-mixin NodeMemoryHighUtilization
                  uid = "memory-high";
                  title = "Memory almost exhausted";
                  data = prometheus "max by (host) (100 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes * 100)";
                  above = 90;
                  for = "15m";
                  summary = "{{ $labels.host }} has been using over 90% of its memory for 15 minutes";
                })
                (rule {
                  # The OOM killer can kill a process without its unit failing
                  uid = "oom-kill";
                  title = "Process killed by OOM killer";
                  data = prometheus "max by (host) (increase(node_vmstat_oom_kill[10m]))";
                  above = 0;
                  for = "0s";
                  summary = "The kernel killed a process on {{ $labels.host }} because it ran out of memory";
                })
                (rule {
                  # node-mixin NodeClockNotSynchronising
                  uid = "clock-not-syncing";
                  title = "Clock not synchronising";
                  data = prometheus "count by (host) (min_over_time(node_timex_sync_status{${onServers}}[5m]) == 0 and node_timex_maxerror_seconds{${onServers}} >= 16)";
                  above = 0;
                  for = "10m";
                  summary = "{{ $labels.host }}'s clock is not synchronising with NTP";
                })
                (rule {
                  # Degrees below each sensor's own critical limit, as reported by its driver; sensors
                  # without a limit (or with a placeholder 0) are skipped
                  uid = "temperature-high";
                  title = "Temperature near critical";
                  data = prometheus "(max by (host, chip, sensor) (node_hwmon_temp_celsius{${onServers}}) - on (host, chip, sensor) min by (host, chip, sensor) (node_hwmon_temp_crit_celsius > 0)) * on (host, chip) group_left (chip_name) max by (host, chip, chip_name) (node_hwmon_chip_names)";
                  above = -5;
                  for = "5m";
                  summary = "{{ $labels.chip_name }} ({{ $labels.chip }}) {{ $labels.sensor }} on {{ $labels.host }} is within 5°C of its critical temperature";
                })
                (rule {
                  # k10temp reports no limit for Tctl (temp1), so use AMD's spec: the Ryzen 7 5800X's
                  # "Max. Operating Temperature (Tjmax)" is 90°C (amd.com product page). Only homelab has
                  # that CPU.
                  uid = "cpu-temperature-high";
                  title = "CPU temperature near Tjmax";
                  data = prometheus ''max by (host, chip_name) (node_hwmon_temp_celsius{host="homelab", sensor="temp1"} * on (host, chip) group_left (chip_name) node_hwmon_chip_names{chip_name="k10temp"})'';
                  above = 85;
                  for = "5m";
                  summary = "{{ $labels.host }}'s CPU has been above 85°C (Tjmax 90°C) for 5 minutes";
                })
                (rule {
                  uid = "host-not-reporting";
                  title = "Host not reporting";
                  # seen in the last hour, but not within Prometheus' ~5m lookback
                  data = prometheus "group by (host) (last_over_time(node_uname_info{${onServers}}[1h])) unless group by (host) (node_uname_info{${onServers}})";
                  above = 0;
                  for = "5m";
                  summary = "{{ $labels.host }} has stopped sending metrics";
                })
                (rule {
                  # Alloy's redis exporter reports redis_up 0 when it can't connect
                  uid = "redis-down";
                  title = "Redis down";
                  data = prometheus "max by (host) (1 - redis_up)";
                  above = 0;
                  for = "2m";
                  summary = "Redis on {{ $labels.host }} is not accepting connections";
                })
                (rule {
                  # All uptime checks run in gatus (gatus.nix): every nginx site, both AdGuards,
                  # postgres, couchdb, immich ML, and the monitoring stack
                  uid = "endpoint-down";
                  title = "Endpoint down";
                  data = prometheus "max by (group, name) (1 - gatus_results_endpoint_success)";
                  above = 0;
                  for = "5m";
                  summary = "{{ $labels.name }} ({{ $labels.group }}) is down";
                })
                (rule {
                  # If gatus stops, its results stop arriving and endpoint-down sees no data (OK);
                  # alloy's scrape reports up 0 instead. Alloy itself stopping is host-not-reporting.
                  uid = "gatus-down";
                  title = "Gatus down";
                  data = prometheus ''max by (host) (1 - up{job="gatus"})'';
                  above = 0;
                  for = "5m";
                  summary = "Gatus on {{ $labels.host }} is not running, so uptime checks have stopped";
                })
                (rule {
                  # Each app's System > Status health checks, via exportarr. Excludes the update and
                  # release-branch checks, and notices pushed by Servarr's servers per version/branch
                  # (e.g. "v5 is currently in beta"). Healthy apps report one series without a source.
                  uid = "arr-health-issue";
                  title = "Media app health issue";
                  data = prometheus ''count by (job, source, type, message) ({__name__=~"(sonarr|radarr|prowlarr)_system_health_issues", source!="", source!~"UpdateCheck|ReleaseBranchCheck|ServerSideNotificationService"} > 0)'';
                  above = 0;
                  for = "6h";
                  summary = "{{ $labels.job }} ({{ $labels.type }}, {{ $labels.source }}): {{ $labels.message }}";
                })
                (rule {
                  uid = "system-unit-failed";
                  title = "Systemd unit failed";
                  # system units only; user units (e.g. steam-launcher) log under user@<uid>.service
                  data = loki ''sum by (host, failed_unit) (count_over_time({syslog_identifier="systemd", unit="init.scope"} |= "Failed with result" | regexp "^(?P<failed_unit>\\S+): Failed with result" [10m]))'';
                  above = 0;
                  for = "0s";
                  summary = "{{ $labels.failed_unit }} failed on {{ $labels.host }}";
                })
                (rule {
                  # Daily restic runs (backup.nix); a failed run is caught by system-unit-failed, this
                  # catches runs that never happened. absent_over_time keeps the selector's labels.
                  # Servers get a day plus slack; the laptop can go days unopened, and its timer is
                  # Persistent, so it catches up when next booted.
                  uid = "backup-missed";
                  title = "Backup missed";
                  data = loki (
                    lib.concatMapStringsSep " or " (
                      host:
                      ''absent_over_time({host="${host}", syslog_identifier="systemd", unit="init.scope"} |= "restic-backups-${host}.service: Deactivated successfully" [${backupWindow host}])''
                    ) backupHosts
                  );
                  above = 0;
                  for = "0s";
                  summary = "{{ $labels.host }} has not completed a backup in its window (${
                    lib.concatMapStringsSep ", " (host: "${host}: ${backupWindow host}") backupHosts
                  })";
                })
                (rule {
                  # Severity 2 is left to CrowdSec's bans on the VPS (crowdsec.nix) and to Explore:
                  # internet scanning trips it constantly
                  uid = "suricata-high-severity";
                  title = "Suricata high-severity alert";
                  data = loki ''sum by (host, signature) (count_over_time({job="suricata", event_type="alert", severity="1"} | json signature="alert.signature" [10m]))'';
                  above = 0;
                  for = "0s";
                  summary = "Suricata on {{ $labels.host }}: {{ $labels.signature }}";
                })
                (rule {
                  # Explicit loads only (security_kernel_read_file); udev and systemd-modules-load load
                  # modules at every boot
                  uid = "tetragon-kernel-module";
                  title = "Kernel module loaded";
                  data = loki ''sum by (host, binary) (count_over_time({job="tetragon", policy="monitor-kernel-modules"} | json function="process_kprobe.function_name", binary="process_kprobe.process.binary" | function="security_kernel_read_file" | binary!~".*/(systemd-udevd|systemd-modules-load|udevadm)$" [10m]))'';
                  above = 0;
                  for = "0s";
                  summary = "{{ $labels.binary }} loaded a kernel module on {{ $labels.host }}";
                })
                (rule {
                  # Tetragon records the real /nix/store binary, not the /run/wrappers one, so match the
                  # tail of the path. sudo is setuid root, so PAM reads /etc/shadow from sudo itself.
                  # systemd starts every unit through an executor that shows up as /proc/self/fd/N
                  # --deserialize, parented to <kernel>; it runs PAM for user@.service on each first
                  # login. Other fd-executed binaries (fileless execution) still alert. Every deploy's
                  # activation also reads them: sops-install-secrets derives its key from the SSH host
                  # key, and update-users-groups.pl (a /nix/store script, only root can place one)
                  # rewrites /etc/shadow.
                  uid = "tetragon-sensitive-file";
                  title = "Sensitive file accessed";
                  data = loki ''sum by (host, binary) (count_over_time({job="tetragon", policy="sensitive-files"} | json binary="process_kprobe.process.binary", args="process_kprobe.process.arguments", parent="process_kprobe.parent.binary" | binary!~".*/(sudo|sshd|sshd-session|sshd-auth|unix_chkpwd|nix-daemon|systemd|sops-install-secrets)$" | (binary!~"/proc/self/fd/[0-9]+" or args!~"--deserialize .*" or parent!="<kernel>") | (binary!~".*/bin/perl" or args!~"-w /nix/store/[a-z0-9]{32}-update-users-groups\\.pl .*") [10m]))'';
                  above = 0;
                  for = "0s";
                  summary = "{{ $labels.binary }} accessed a sensitive file on {{ $labels.host }}";
                })
                (rule {
                  uid = "tetragon-exec-from-tmp";
                  title = "Program run from a temp directory";
                  data = loki ''sum by (host, binary) (count_over_time({job="tetragon", event="process_exec"} | json binary="process_exec.process.binary" | binary=~"/(tmp|var/tmp|dev/shm)/.*" [10m]))'';
                  above = 0;
                  for = "0s";
                  summary = "{{ $labels.binary }} was executed on {{ $labels.host }}";
                })
                (rule {
                  uid = "error-log-spike";
                  title = "Error log spike";
                  data = loki ''sum by (host, unit) (count_over_time({level=~"emerg|alert|crit|error", ${onServers}} [10m]))'';
                  above = 100;
                  for = "10m";
                  summary = "{{ $labels.unit }} on {{ $labels.host }} logged over 100 errors in 10 minutes";
                })
              ];
            }
          ];
        };
      };
    };
}
