# Coding agents and the hooks other tools add to them.
#
# Amp, Claude Code, Codex, opencode and pi release almost daily and T3 Code updates them in
# place, which only works when each comes from its own installer. Nix makes sure they're
# installed (activation below) and owns their config; the tools own their binaries.
# Cloudflare's `cf` CLI is installed the same way: it's in beta and releases too often to pin.
#
# atuin's hooks (`atuin hook install <agent>`) are declared here; herdr and orca install
# their own helper scripts, and the hook entries below only call them when present.
{ config, lib, pkgs, ... }:
let
  json = pkgs.formats.json { };

  # npm globals go here instead of the read-only Nix node prefix; T3 Code detects
  # this prefix from the install path and updates with `npm install -g --prefix`.
  npmPrefix = "$HOME/.local";

  atuinHook = agent: matcher: [
    {
      inherit matcher;
      hooks = [
        {
          type = "command";
          command = "atuin hook ${agent}";
        }
      ];
    }
  ];

  herdrSessionStart = script: [
    {
      matcher = "*";
      hooks = [
        {
          type = "command";
          command = ''if [ -f "${script}" ]; then bash "${script}" session; fi'';
          timeout = 10;
        }
      ];
    }
  ];

  direnvLoad = ''eval "$(DIRENV_NONINTERACTIVE=1 DIRENV_LOG_FORMAT= ${config.programs.direnv.package}/bin/direnv export bash 2>/dev/null)"'';

  claudeSettings = json.generate "claude-settings.json" {
    agentPushNotifEnabled = true;
    attribution = {
      commit = "";
      pr = "";
      sessionUrl = false;
    };
    theme = "auto";
    tui = "fullscreen";
    skipDangerousModePermissionPrompt = true;
    hooks = {
      PreToolUse = atuinHook "claude-code" "Bash";
      PostToolUse = atuinHook "claude-code" "Bash";
      PostToolUseFailure = atuinHook "claude-code" "Bash";
      SessionStart = herdrSessionStart "$HOME/.claude/hooks/herdr-agent-state.sh" ++ [
        {
          hooks = [
            {
              # Claude restores its PATH snapshot after .zshenv; load direnv afterwards.
              type = "command";
              command = ''grep -qxF ${lib.escapeShellArg direnvLoad} "$CLAUDE_ENV_FILE" 2>/dev/null || echo ${lib.escapeShellArg direnvLoad} >> "$CLAUDE_ENV_FILE"'';
            }
          ];
        }
      ];
    };
  };

  # Only hooks.json: config.toml stays Codex's, the app records trusted projects there.
  codexHooks = json.generate "codex-hooks.json" {
    hooks = {
      PreToolUse = atuinHook "codex" "^Bash$";
      PostToolUse = atuinHook "codex" "^Bash$";
      PostToolUseFailure = atuinHook "codex" "^Bash$";
      SessionStart = herdrSessionStart "$HOME/.codex/herdr-agent-state.sh";
    };
  };

  # Agents and tools such as Rex write these files too, so Nix merges its settings into them
  # instead of linking a read-only copy. Objects merge recursively and Nix wins for the keys it
  # declares. Hook events are lists that others add to, so Nix replaces only the entries it
  # wrote on the previous switch, recorded in .nix-managed-hooks.json next to the file.
  # Runs before Home Manager removes an old symlink to the file, which becomes a regular file.
  mergeAgentJsonProgram = ''
    def drop($xs): map(. as $e | select(any($xs[]; . == $e) | not));
    ($current[0] // {}) as $c | $managed[0] as $n | ($previous[0] // {}) as $p
    | if ($c | type) != "object" then error("\($file) must be a JSON object") else . end
    | ($c.hooks // {}) as $h | ($n.hooks // {}) as $nh
    | (reduce ((($h | keys) + ($nh | keys)) | unique)[] as $k ({};
        .[$k] = ((($h[$k] // []) | drop($p[$k] // []) | drop($nh[$k] // [])) + ($nh[$k] // [])))
      | with_entries(select(.value != []))) as $hooks
    | ($c * ($n | del(.hooks))) + { hooks: $hooks }
  '';

  mergeAgentJson = name: target: managed: lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ] ''
    merge${name}() (
      set -eu
      target="${target}"
      state="$(dirname "$target")/.nix-managed-hooks.json"
      mkdir -p "$(dirname "$target")"
      if [ -L "$target" ] && [ ! -e "$target" ]; then
        echo "$target is a broken symlink" >&2
        exit 1
      fi
      current=/dev/null
      if [ -e "$target" ]; then current="$target"; fi
      previous=/dev/null
      if [ -e "$state" ]; then previous="$state"; fi
      temp=$(mktemp "$target.XXXXXXXX")
      trap 'rm -f "$temp" "$temp.hooks"' EXIT
      ${pkgs.jq}/bin/jq -n -e --arg file "$target" \
        --slurpfile current "$current" --slurpfile managed ${managed} --slurpfile previous "$previous" \
        ${lib.escapeShellArg mergeAgentJsonProgram} > "$temp"
      ${pkgs.jq}/bin/jq -e '.hooks // {}' ${managed} > "$temp.hooks"
      mv -f "$temp" "$target"
      mv -f "$temp.hooks" "$state"
    )
    run merge${name}
  '';

  installerPath = lib.makeBinPath (with pkgs; [
    bash
    coreutils
    curl
    findutils
    gawk
    gnugrep
    gnused
    gnutar
    gzip
    nodejs_24
    unzip
    xz
  ]);

  # Other Claude Code config dirs (CLAUDE_CONFIG_DIR) on this machine, such as a second account's.
  # Each gets the same CLAUDE.md and Nix settings as ~/.claude, and links to its skills.
  claudeExtraDirs = config.agents.claude.extraConfigDirs;
in
{
  options.agents.claude.extraConfigDirs = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    example = [ ".claude_personal" ];
    description = "Claude Code config dirs, relative to home, kept in step with ~/.claude.";
  };

  config = lib.mkMerge [
    {
      home.sessionVariables.NPM_CONFIG_PREFIX = npmPrefix;

      # Install each agent only if it's missing; afterwards it updates itself (or T3 Code does).
      # A failed download warns instead of failing the switch. Each install says what it does
      # first: the installers print little, and npm nothing until it is done.
      home.activation.codingAgents = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        (
          # installers check PATH for their bin dir; without it Codex's tries to edit
          # ~/.zprofile, which Nix owns
          export PATH="$HOME/.local/bin:${installerPath}:/usr/bin:/bin"
          export NPM_CONFIG_PREFIX="${npmPrefix}"

          if [ ! -x "$HOME/.local/bin/claude" ]; then
            noteEcho "Installing Claude Code"
            run ${pkgs.bash}/bin/bash -c 'curl -fsSL https://claude.ai/install.sh | bash' \
              || warnEcho "Claude Code install failed; rerun the switch to retry"
          fi

          # binary in ~/.amp/bin, symlinked into ~/.local/bin
          if [ ! -x "$HOME/.local/bin/amp" ]; then
            noteEcho "Installing Amp"
            run ${pkgs.bash}/bin/bash -c 'curl -fsSL https://ampcode.com/install.sh | bash' \
              || warnEcho "Amp install failed; rerun the switch to retry"
          fi

          if [ ! -x "$HOME/.local/bin/codex" ]; then
            noteEcho "Installing Codex"
            CODEX_NON_INTERACTIVE=1 run ${pkgs.bash}/bin/bash -c 'curl -fsSL https://chatgpt.com/codex/install.sh | sh' \
              || warnEcho "Codex install failed; rerun the switch to retry"
          fi

          for pkg in @opencode/cli @earendil-works/pi-coding-agent cf; do
            if [ ! -d "$NPM_CONFIG_PREFIX/lib/node_modules/$pkg" ]; then
              noteEcho "Installing $pkg with npm"
              run npm install -g --prefix "$NPM_CONFIG_PREFIX" --allow-scripts="$pkg" "$pkg" \
                || warnEcho "$pkg install failed; rerun the switch to retry"
            fi
          done
        )
      '';

      programs.claude-code = {
        enable = true;
        package = null; # native install in ~/.local/bin, self-updating
      };

      home.activation.claudeSettings = mergeAgentJson "ClaudeSettings" "$HOME/.claude/settings.json" claudeSettings;
      home.activation.codexHooks = mergeAgentJson "CodexHooks" "$HOME/.codex/hooks.json" codexHooks;

      # Rex's skill and its session hook in each agent (docs/rex.md): what the Install button in
      # Rex for Mac's onboarding does. rex adds its hook to the files merged above and keeps the
      # rest; a run that finds everything current changes nothing. It runs after the agents and
      # Rex for Mac are installed, so that it finds them. A machine without Rex skips it.
      home.activation.rexSkill = lib.hm.dag.entryAfter [ "writeBoundary" "codingAgents" "feedApps" "claudeSettings" "codexHooks" ] ''
        for rex in ${config.home.profileDirectory}/bin/rex /run/current-system/sw/bin/rex; do
          # on a Mac, the rex wrapper fails when Rex for Mac is not installed
          if [ -x "$rex" ] && "$rex" version >/dev/null 2>&1; then
            run --quiet "$rex" skill setup --autostart=false \
              || warnEcho "rex skill setup failed; rerun the switch to retry"
            break
          fi
        done
      '';

      xdg.configFile."opencode/plugins/atuin.ts".source = ./files/opencode-atuin.ts;
      home.file.".pi/agent/extensions/atuin.ts".source = ./files/pi-atuin.ts;

      # Shared user-level instructions for coding agents.
      home.file.".claude/CLAUDE.md".source = ./files/AGENTS.md;        # Claude Code (+ OpenCode fallback)
      home.file.".codex/AGENTS.md".source = ./files/AGENTS.md;         # Codex
      home.file.".gemini/config/AGENTS.md".source = ./files/AGENTS.md; # Antigravity
      home.file.".pi/agent/AGENTS.md".source = ./files/AGENTS.md;      # Pi
      xdg.configFile."AGENTS.md".source = ./files/AGENTS.md;           # Amp
    }
    {
      home.file = lib.genAttrs (map (dir: "${dir}/CLAUDE.md") claudeExtraDirs)
        (_: { source = ./files/AGENTS.md; });

      home.activation = lib.mkMerge (map
        (dir:
          let id = lib.strings.sanitizeDerivationName dir; in {
            "claudeSettings-${id}" = mergeAgentJson "ClaudeSettings_${lib.replaceStrings [ "-" "." ] [ "_" "_" ] id}"
              "$HOME/${dir}/settings.json" claudeSettings;

            # Link each skill in ~/.claude/skills that this dir lacks, and drop links whose skill is
            # gone. Skills the dir has itself (such as Claude's own `synced`) stay. After rexSkill,
            # which installs one.
            "claudeSkills-${id}" = lib.hm.dag.entryAfter [ "writeBoundary" "rexSkill" ] ''
              skills="$HOME/${dir}/skills"
              run mkdir -p "$skills"
              for link in "$skills"/*; do
                if [ -L "$link" ] && [ ! -e "$link" ]; then
                  case "$(readlink "$link")" in
                    "$HOME/.claude/skills/"*) run rm "$link" ;;
                  esac
                fi
              done
              for skill in "$HOME/.claude/skills"/*; do
                [ -e "$skill" ] || continue
                name=$(basename "$skill")
                if [ ! -e "$skills/$name" ] && [ ! -L "$skills/$name" ]; then
                  run ln -s "$skill" "$skills/$name"
                fi
              done
            '';
          })
        claudeExtraDirs);
    }
  ];
}
