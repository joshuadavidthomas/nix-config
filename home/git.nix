# Identity is shared. WSL and dev-vm sign commits with the 1Password key through 1Password's
# signer. The Macs sign with their own key, and the lab boxes and the Deck with the lab key;
# opnix writes each to a file (modules/darwin/home.nix, modules/nixos/server.nix, hosts/deck).
# The work laptop sets its own email.
{ lib, vars, ... }: {
  programs.git = {
    enable = true;
    settings.user.name = vars.name;
    settings.user.email = lib.mkDefault vars.email;
    signing = {
      format = "ssh";
      key = lib.mkDefault vars.keys.signing;
      signByDefault = true;
    };
  };

  programs.gh = {
    enable = true;
    settings = {
      git_protocol = "ssh";
      aliases.co = "pr checkout";
    };
    gitCredentialHelper.enable = true; # git over HTTPS to github.com uses gh's token
  };

  programs.jujutsu = {
    enable = true;
    settings.user.name = vars.name;
    settings.user.email = lib.mkDefault vars.email;
  };
}
