# The work MacBook. Its account is in mac.json.
{ vars, ... }: {
  # local models at omlx.localhost (docs/omlx.md), behind Caddy's *.localhost names
  # swamp serves on the tailnet (docs/swamp.md)
  imports = [ ./caddy.nix ./omlx.nix ./swamp.nix ];

  # A second Claude Code account (CLAUDE_CONFIG_DIR=~/.claude_personal), kept in step with
  # ~/.claude (home/agents.nix).
  home-manager.users.${vars.user}.agents.claude.extraConfigDirs = [ ".claude_personal" ];
}
