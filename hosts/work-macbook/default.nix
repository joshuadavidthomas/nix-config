# The work MacBook. Its account is in mac.json.
{ vars, ... }: {
  imports = [ ./swamp.nix ]; # swamp serves on the tailnet (docs/swamp.md)

  # A second Claude Code account (CLAUDE_CONFIG_DIR=~/.claude_personal), kept in step with
  # ~/.claude (home/agents.nix).
  home-manager.users.${vars.user}.agents.claude.extraConfigDirs = [ ".claude_personal" ];
}
