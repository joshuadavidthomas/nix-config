# Everything the homelab boxes have in common. Each hosts/lab-N adds its hostname, disk
# and generated hardware config.
{ config, lib, pkgs, inputs, vars, ... }:
let
  # your Tailscale login, as Rex names you (docs/rex.md)
  tailscaleLogin = "tailscale:joshuadavidthomas@github";

  # node_exporter's collectors that Grafana shows live, scraped faster than the rest. Every
  # counter that a dashboard draws as a rate is here: a rate over Grafana's 40 s window needs a
  # sample in each window, and the slow scrape is 60 s. cpufreq is a gauge, here so the clock
  # speed on the Machine dashboard moves with its CPU.
  liveCollectors = [
    "cpu" "cpufreq" "meminfo" "loadavg" "netdev" "diskstats" "pressure" "stat" "vmstat"
    "netstat" "softnet" "schedstat"
  ];
  # node_exporter with only (collect) or all but (exclude) the live collectors
  nodeExporterUrl = param: "http://127.0.0.1:${toString config.services.prometheus.exporters.node.port}/metrics?"
    + lib.concatMapStringsSep "&" (c: "${param}%5B%5D=${c}") liveCollectors;
in
{
  imports = [ inputs.rex.nixosModules.default ];

  nix.settings.trusted-users = [ "root" vars.user ];
  nix.gc = { automatic = true; options = "--delete-older-than 30d"; };

  # firmware updates from LVFS: a daily timer refreshes the list; installing one is by hand
  # (docs/changes.md#update-firmware), because it reboots the box
  services.fwupd.enable = true;

  # Each box builds and applies itself from GitHub (docs/changes.md#apply-a-change), from any
  # machine that can SSH in: `ssh lab-2 rebuild`, or `ssh lab-2 rebuild test my-branch` to try
  # a pushed branch until the next reboot. Only commits reach a box.
  environment.systemPackages = [
    pkgs.htop
    (pkgs.writeShellScriptBin "rebuild" ''
      # rebuild [ACTION [REF]]: ACTION is nixos-rebuild's (switch, boot, test...), REF a branch,
      # tag or commit of the repo on GitHub. --refresh: a branch moves, so don't use a cached copy.
      # nixos-rebuild runs in its own unit, `rebuild`, with its output in the journal, and this
      # only follows it. A switch that restarts tailscaled or sshd drops the SSH session; if
      # the switch wrote to that session, it died half-done. Read a dropped run's end with
      # `journalctl -u rebuild`. One rebuild at a time: a second one fails, the unit exists.
      sudo journalctl --follow --output=cat --lines=0 --unit=rebuild &
      follow=$!
      sudo systemd-run --unit=rebuild --collect --wait --quiet --service-type=exec \
        --setenv=PATH=/run/wrappers/bin:/run/current-system/sw/bin \
        /run/current-system/sw/bin/nixos-rebuild "''${1:-switch}" --refresh \
        --flake "github:joshuadavidthomas/nix-config?ref=''${2:-main}#${config.networking.hostName}"
      status=$?
      sleep 1 # the journal's last lines
      sudo kill "$follow"
      exit "$status"
    '')
  ];

  # Nix's logins for the flake's inputs, so a box can fetch them itself: a GitHub token for
  # yonder, a private repo, and Rex's package token (docs/rex.md). opnix writes each token
  # alone; nix-credentials writes them in Nix's formats, at boot and when opnix changes them.
  services.onepassword-secrets.secrets = {
    githubToken.reference = "op://dotfiles/Lab GitHub token/password";
    rexToken.reference = "op://dotfiles/Rex packages/password";
  };
  nix.settings.netrc-file = "/var/lib/nix-credentials/netrc";
  nix.extraOptions = "!include /var/lib/nix-credentials/access-tokens.conf"; # skipped while missing
  # Readable by wheel: when a user cannot look inside this directory, Nix drops all of
  # /etc/nix/nix.conf for that user, flakes included. Users fetch yonder too, with the token.
  systemd.services.nix-credentials = {
    wantedBy = [ "multi-user.target" ];
    wants = [ "opnix-secrets.service" ];
    after = [ "opnix-secrets.service" ];
    serviceConfig = {
      Type = "oneshot";
      # stays active, so a switch restarts it when the unit changes; it skips inactive units
      RemainAfterExit = true;
      Group = "wheel";
      StateDirectory = "nix-credentials";
      StateDirectoryMode = "0750";
      UMask = "0027";
    };
    script = let
      inherit (config.services.onepassword-secrets) secretPaths;
    in ''
      # write FILE TOKEN FORMAT, once opnix has the token
      write() {
        [ -s "$2" ] || return 0
        printf "$3" "$(cat "$2")" > "$STATE_DIRECTORY/$1.tmp"
        mv "$STATE_DIRECTORY/$1.tmp" "$STATE_DIRECTORY/$1"
      }
      write access-tokens.conf ${secretPaths.githubToken} 'access-tokens = github.com=%s\n'
      write netrc ${secretPaths.rexToken} 'machine pkgs.superlogical.com login rex password %s\n'
    '';
  };
  # a path unit only starts its unit, which does nothing to an active one, so it restarts it
  systemd.paths.nix-credentials = {
    wantedBy = [ "paths.target" ];
    pathConfig.PathChanged = with config.services.onepassword-secrets.secretPaths; [ githubToken rexToken ];
    pathConfig.Unit = "nix-credentials-restart.service";
  };
  systemd.services.nix-credentials-restart = {
    serviceConfig.Type = "oneshot";
    script = "systemctl restart nix-credentials.service";
  };

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  hardware.enableRedistributableFirmware = true; # NIC firmware and CPU microcode

  # Swap, compressed in memory (up to half of it, zstd): when memory runs out, a build or a VM
  # slows down instead of being killed. No swap partition (modules/nixos/single-disk.nix).
  zramSwap.enable = true;

  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
    settings.KbdInteractiveAuthentication = false;
  };
  users.users.${vars.user}.openssh.authorizedKeys.keys = [ vars.keys.controller ];
  security.sudo.wheelNeedsPassword = false;

  # Amp orbs log in as orb, over Tailscale SSH (docs/orbs.md). Agents' files stay out of josh's
  # and root's homes, and each root command goes through sudo, so the journal records it. Not
  # a boundary: wheel has passwordless sudo here.
  users.users.orb = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
  };

  # Commits on the lab boxes are signed with one shared key from 1Password (docs/decisions.md).
  services.onepassword-secrets.secrets.gitSigningKey = {
    reference = "op://dotfiles/Lab signing key/private key?ssh-format=openssh";
    owner = vars.user;
    group = "users";
  };
  home-manager.users.${vars.user}.programs.git.signing.key =
    config.services.onepassword-secrets.secretPaths.gitSigningKey;

  # A new lab box joins the tailnet on its first boot, tagged lab, with the secret of a
  # Tailscale OAuth client (docs/new-lab-box.md). tailscaled-autoconnect logs in only when the
  # box is logged out, so a box that is already on the tailnet keeps its node.
  services.onepassword-secrets.secrets.tailscaleAuthKey.reference =
    "op://dotfiles/Homelab Tailscale OAuth/client secret";
  services.tailscale = {
    enable = true;
    authKeyFile = config.services.onepassword-secrets.secretPaths.tailscaleAuthKey;
    # keys from an OAuth client are ephemeral unless told otherwise
    authKeyParameters = { ephemeral = false; preauthorized = true; };
    extraUpFlags = [ "--advertise-tags=tag:lab" ];
    # Tailscale SSH: the tailnet policy (tailscale-acls) decides who logs in as whom, so
    # Amp orbs reach the box with no keys to manage. Set on every apply, not only at login.
    extraSetFlags = [ "--ssh" ];
  };
  systemd.services.tailscaled-autoconnect = {
    wants = [ "opnix-secrets.service" ];
    after = [ "opnix-secrets.service" ];
  };
  networking.firewall.trustedInterfaces = [ "tailscale0" ];

  # Rex's login server (docs/rex.md): it asks the box's tailscaled who each caller is and runs
  # a Rex server as the account they may use, so sessions survive its restarts and upgrades.
  # It listens through Tailscale Serve, in HTTPS on Rex's own port, 7297, at
  # lab-1.tail014d2.ts.net: Rex for iOS needs HTTPS. tailscale0 is trusted, and the tailnet
  # policy lets members in and keeps orbs out. The module also installs `rex` and its terminfo.
  services.rex.loginServer = {
    enable = true;
    accounts.${vars.user}.principals = [ tailscaleLogin ];
    defaults.${tailscaleLogin} = vars.user;
    tailscaleServe.enable = true; # port 7297
  };

  # Monitoring (docs/research/homelab-monitoring.md). The exporters listen on localhost only:
  # tailscale0 is trusted, so on 0.0.0.0 every tailnet node could read them. Vector scrapes
  # them, reads the journal, and sends both to the monitor over the tailnet (docs/monitor.md).
  # It buffers to disk, so an outage of the monitor or the ISP leaves no gap, though the queued
  # samples arrive thinned (docs/roadmap.md).
  services.prometheus.exporters.node = {
    enable = true;
    listenAddress = "127.0.0.1";
    enabledCollectors = [ "systemd" ]; # unit states, in place of container metrics
    extraFlags = [
      # when each unit started: how long each yonder VM has been up, on the dashboards
      "--collector.systemd.enable-start-time-metrics"
      # node_cpu_info, a series per thread with its core and model: cores and threads, on the
      # dashboards
      "--collector.cpu.info"
    ];
  };
  services.prometheus.exporters.smartctl = {
    enable = true; # drive health; scans every disk
    listenAddress = "127.0.0.1";
  };
  services.vector = {
    enable = true;
    journaldAccess = true;
    settings = {
      # Two speeds, so Grafana feels live: what is watched live every 10 s (about a quarter of
      # the series), everything else every 60 s. node_exporter serves each
      # set of collectors at its own URL; the SMART exporter reads the drives each 60 s anyway.
      # tailscaled serves its client metrics (traffic direct or through a DERP relay, health
      # warnings) to the box itself at 100.100.100.100.
      sources.fast = {
        type = "prometheus_scrape";
        endpoints = [ (nodeExporterUrl "collect") ];
        scrape_interval_secs = 10;
      };
      sources.slow = {
        type = "prometheus_scrape";
        endpoints = [
          (nodeExporterUrl "exclude")
          "http://127.0.0.1:${toString config.services.prometheus.exporters.smartctl.port}/metrics"
          "http://100.100.100.100/metrics"
        ];
        scrape_interval_secs = 60;
      };
      # yonderd's own metrics, every 10 s: its ledger (what it admits and what its machines
      # reserve), its machines by state, its operations, and each machine's VM as the host sees
      # it from outside (CPU and memory of its unit, its TAP, its disk and console counters from
      # Firecracker), labelled by the machine's ID and name. yonderd serves them on 127.0.0.1
      # only (its --metrics-listen), as node_exporter does. Only on a yonder host.
      sources.yonder = lib.mkIf config.services.yonder.enable {
        type = "prometheus_scrape";
        endpoints = [ "http://127.0.0.1:9466/metrics" ];
        scrape_interval_secs = 10;
      };
      # Each systemd unit's CPU and memory, from its cgroup, every 10 s: what is using the box,
      # each yonder VM (its unit, yonder-vm-<ID>.service) among them. Only Vector's cgroups
      # collector; node_exporter has the rest.
      sources.units = {
        type = "host_metrics";
        collectors = [ "cgroups" ];
        cgroups.levels = 3; # the root, the slices, and the units in them
        scrape_interval_secs = 10;
      };
      sources.journal.type = "journald";
      sources.vector.type = "internal_metrics";
      # The exporters' own Go runtime and HTTP handler stats; everything node_* and smartctl_*
      # stays, for the stock dashboards
      transforms.useful = {
        type = "filter";
        inputs = [ "fast" "slow" ] ++ lib.optional config.services.yonder.enable "yonder";
        condition = ''!match(string!(.name), r'^(go|process|promhttp)_')'';
      };
      # Of Vector's own metrics, only what shows a backlog or lost events
      transforms.vectorHealth = {
        type = "filter";
        inputs = [ "vector" ];
        # inside Vector its own metrics are named without the vector_ prefix, in the namespace vector
        condition = ''.namespace == "vector" && match(string!(.name), r'^(buffer_|component_errors_total$|component_discarded_events_total$)')'';
      };
      # A unit's CPU time and the memory it holds (anon: not the file cache it could give back),
      # for each unit in a slice: system.slice/nix-daemon.service, user.slice/user-1000.slice.
      # Not the slices themselves, which would count their units twice, and not mounts or
      # sockets. Inside Vector these are named without the host_ prefix, in the namespace host.
      transforms.unitsUseful = {
        type = "filter";
        inputs = [ "units" ];
        condition = ''.namespace == "host" && includes(["cgroup_cpu_usage_seconds_total", "cgroup_memory_anon_bytes"], .name) && match(string!(.tags.cgroup), r'^[^/]+/[^/]+\.(service|scope|slice)$')'';
      };
      transforms.unitsNamed = {
        type = "remap";
        inputs = [ "unitsUseful" ];
        source = ''
          .tags.unit = replace(string!(.tags.cgroup), r'^.*/', "")
          del(.tags.collector)
        '';
      };
      transforms.metrics = {
        type = "remap";
        inputs = [ "useful" "vectorHealth" "unitsNamed" ];
        # instance and job are what the stock dashboards select by
        source = ''
          .tags.host = "${config.networking.hostName}"
          .tags.instance = .tags.host
          name = string!(.name)
          .tags.job = if .namespace == "vector" { "vector" } else if .namespace == "host" { "units" } else if starts_with(name, "smartctl_") { "smartctl" } else if starts_with(name, "tailscaled_") { "tailscale" } else if starts_with(name, "yonder_") { "yonder" } else { "node" }
        '';
      };
      sinks.victoriametrics = {
        type = "prometheus_remote_write";
        inputs = [ "metrics" ];
        endpoint = "http://monitor:8428/api/v1/write";
        healthcheck.enabled = false; # VictoriaMetrics answers 204, which the check counts as failure
        # about 1.5 GB a day of samples at 30 s, so a day or two of outage at two speeds
        buffer = { type = "disk"; max_size = 4 * 1024 * 1024 * 1024; when_full = "block"; };
      };
      # VictoriaLogs takes Elasticsearch's bulk API. One log stream for each box and unit.
      sinks.victorialogs = {
        type = "elasticsearch";
        inputs = [ "journal" ];
        endpoints = [ "http://monitor:9428/insert/elasticsearch/" ];
        mode = "bulk";
        api_version = "v8";
        healthcheck.enabled = false;
        query = {
          _msg_field = "message";
          _time_field = "timestamp";
          _stream_fields = "host,_SYSTEMD_UNIT";
        };
        buffer = { type = "disk"; max_size = 1024 * 1024 * 1024; when_full = "block"; };
      };
      # What this box sends, and Vector's own metrics: curl 127.0.0.1:9598/metrics
      sinks.preview = {
        type = "prometheus_exporter";
        inputs = [ "metrics" "vector" ];
        address = "127.0.0.1:9598";
      };
    };
  };


  system.stateVersion = "26.05"; # set at install; never bump it
}
