# oMLX on the work MacBook: one local OpenAI- and Anthropic-compatible server for the local
# models, at https://omlx.localhost (caddy.nix) for opencode and pi (docs/omlx.md). oMLX loads a
# model on its first request, unloads it after ttl_seconds idle, and evicts the least recently
# used one when the next needs the memory. Qwen4 runs on Splash, which oMLX starts for it;
# the others run in oMLX itself, Glimmer with its DFlash-2 drafter.
#
# The weights are LM Studio's downloads in ~/.lmstudio/models; LM Studio only downloads them.
# A model is a symlink in ~/.omlx/models named for the id clients use, so add one to `models`
# below after downloading it in LM Studio.
{ config, lib, pkgs, vars, ... }:
let
  home = config.users.users.${vars.user}.home;
  lmstudio = "${home}/.lmstudio/models";
  base = "${home}/.omlx"; # oMLX's own default base path
  port = 8765; # loopback only; caddy.nix serves it as omlx.localhost

  # id (what clients ask for) -> the weights and oMLX's settings for it
  models = {
    "qwen4-35b-a3b" = {
      path = "${lmstudio}/lmstudio-community/Qwen4-35B-A3B-MLX-4bit";
      settings = {
        # Splash serves Qwen4 about 35% faster than oMLX's MLX path, and needs its DFlash2 draft
        external_engine = "splash";
        dflash_draft_model = "${lmstudio}/RadixArk/Qwen4-35B-A3B-Dflash2";
      };
    };
    "qwen3.8-27b" = {
      path = "${lmstudio}/lmstudio-community/Qwen3.8-27B-MLX-4bit";
      settings = { };
    };
    "muse-glimmer-1.5-30b" = {
      path = "${lmstudio}/Shiftedx/Muse-Glimmer-1.5-30B-QAD-INT4-Vision-MLX";
      settings = {
        # about 2x the decode speed of Glimmer alone
        dflash_enabled = true;
        dflash_draft_model = "${lmstudio}/kaisers/Muse-Glimmer-1.5-30B-DFlash2-MLX-4bit";
        dflash_draft_quant_enabled = false; # the draft is already 4-bit
        dflash_block_size = 8;
        # Glimmer defaults to xhigh, which spends long answers on reasoning; a client's
        # reasoning effort still applies to its own requests
        chat_template_kwargs.reasoning_effort = "low";
      };
    };
  };

  modelSettings = pkgs.writeText "omlx-model-settings.json" (builtins.toJSON {
    version = 4;
    models = lib.mapAttrs
      (_: m: {
        max_context_window = 131072;
        ttl_seconds = 900; # unload after 15 minutes idle, like LM Studio's TTL
      } // m.settings)
      models;
  });

  # merged over the settings.json oMLX keeps, so its own state stays
  serverSettings = pkgs.writeText "omlx-settings.json" (builtins.toJSON {
    integrations = {
      # LM Studio's Splash options; oMLX's own defaults (int8 KV, bf16) were about 15% slower
      splash_kv_format = "bf16";
      splash_activations = "auto";
      splash_ssd_cache_gb = 30;
    };
  });

  start = pkgs.writeShellScript "omlx-start" ''
    set -eu
    mkdir -p ${lib.escapeShellArg "${base}/models"}
    cd ${lib.escapeShellArg base}
    # the models are exactly the list above: drop the old links, then link each one
    find models -mindepth 1 -maxdepth 1 -type l -delete
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (id: m:
      "ln -s ${lib.escapeShellArg m.path} ${lib.escapeShellArg "models/${id}"}") models)}
    install -m 0644 ${modelSettings} model_settings.json
    if [ -s settings.json ]; then
      ${pkgs.jq}/bin/jq -s '.[0] * .[1]' settings.json ${serverSettings} > settings.json.new
      mv settings.json.new settings.json
    else
      install -m 0644 ${serverSettings} settings.json
    fi
    exec ${config.homebrew.prefix}/opt/omlx/bin/omlx serve \
      --base-path ${lib.escapeShellArg base} \
      --model-dir ${lib.escapeShellArg "${base}/models"} \
      --host 127.0.0.1 --port ${toString port} \
      --memory-guard-gb 34 \
      --paged-ssd-cache-max-size 30GB
  '';
in
{
  homebrew.taps = [
    # oMLX's formula is in its own repo, not a homebrew-omlx one
    { name = "jundot/omlx"; clone_target = "https://github.com/jundot/omlx"; trusted = true; }
    { name = "incoai/tap"; trusted = true; }
  ];
  homebrew.brews = [
    # Built from source. The custom kernels need Xcode's Metal Toolchain (modules/darwin);
    # without them the formula asks to continue and Qwen models take slower paths.
    { name = "jundot/omlx/omlx"; args = [ "with-custom-kernel" ]; }
    "incoai/tap/splash" # oMLX finds it in Homebrew's bin and starts it for Qwen4
  ];

  # oMLX's Homebrew service runs a bare `omlx serve`; this runs it with the settings above.
  launchd.user.agents.omlx.serviceConfig = {
    ProgramArguments = [ "${start}" ];
    EnvironmentVariables = {
      PATH = "${config.homebrew.prefix}/bin:/usr/bin:/bin:/usr/sbin:/sbin";
      OMLX_SUPERVISED = "launchd"; # its dashboard's restart button relies on KeepAlive
    };
    RunAtLoad = true;
    KeepAlive = true;
    ThrottleInterval = 10;
    ProcessType = "Interactive"; # full GPU and CPU priority, as the formula's service has
    StandardOutPath = "${home}/Library/Logs/omlx.log";
    StandardErrorPath = "${home}/Library/Logs/omlx.log";
  };

  caddy.sites."omlx.localhost" = ''
    reverse_proxy 127.0.0.1:${toString port}
  '';
}
