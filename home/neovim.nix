# The config lives in its own repo (github.com/joshuadavidthomas/nvim); Nix provides
# the editor and providers and makes sure the checkout exists.
{ lib, pkgs, ... }:
let
  # cc for tree-sitter parsers; the Mac uses Xcode's
  compilers = lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.gcc ];
in
{
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;
    withNodeJs = true; # node provider (was npm:neovim under mise)
    # leaves the python provider enabled; the config's globals.lua points it at the
    # repo's uv-managed .venv (pynvim plus the spotify rplugin workspace)
    withPython3 = true;
    withRuby = false;
    sideloadInitLua = true; # never write ~/.config/nvim/init.lua
    extraPackages = [ pkgs.tree-sitter ] ++ compilers;
  };

  home.activation.nvimConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -e "$HOME/.config/nvim" ]; then
      noteEcho "Cloning the Neovim config"
      run ${lib.getExe pkgs.git} clone https://github.com/joshuadavidthomas/nvim "$HOME/.config/nvim"
    fi
    # every switch: a no-op when the venv is current, and it repairs one that a failed run left.
    # The first one builds the venv, which takes a while, so it shows uv's progress.
    if [ -d "$HOME/.config/nvim/.venv" ]; then
      quiet=--quiet
    else
      noteEcho "Building the Neovim Python environment"
      quiet=
    fi
    run ${lib.getExe pkgs.uv} sync $quiet --project "$HOME/.config/nvim" --locked \
      || warnEcho "nvim: python provider venv failed; run 'uv sync' in ~/.config/nvim"
  '';
}
