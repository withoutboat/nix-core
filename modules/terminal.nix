{ ... }:
{
  # Register Zsh as a system login shell. User-level shell configuration
  # and tools are managed by nix-home.
  programs.zsh.enable = true;
}
