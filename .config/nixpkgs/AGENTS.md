# Agent Guidelines for Nix Configuration Repository

## Build/Update Commands
- **Update configuration**: `./update-nix [system|home] [config-name]` (defaults to system when available, otherwise standalone home-manager; system rebuilds include home-manager)
- **Test updaters**: `python3 -m unittest discover -s tests -p 'test_*.py'` (mocked commands; no real updates, signing, or switches)
- **Validate flake**: `nix flake check` (validates flake syntax and builds)
- **Format code**: `nix fmt` (uses the Alejandra formatter configured in `flake.nix`)
- **Build home config**: `nix build .#homeConfigurations."toma@server".activationPackage`
- **Build darwin config**: `nix build .#darwinConfigurations.apollo.system`
- **Build nixos config**: `nix build .#nixosConfigurations.james.config.system.build.toplevel`
- **Dry run**: Add `--dry-run` to darwin-rebuild/nixos-rebuild commands
- **List configs**: `nix eval .#homeConfigurations --apply builtins.attrNames`

## Code Style Guidelines
- **File structure**: Use modular approach with profiles in `modules/{darwin,nixos,home-manager}/profiles/`
- **Imports**: Place at top of file, use relative paths (`./development/nix.nix`), empty line after
- **Formatting**: 2-space indentation, no trailing whitespace; run `nix fmt` before committing
- **Comments**: Use `#` for explanatory comments, avoid inline comments
- **Naming**: Use kebab-case for files (`base.nix`), camelCase for attributes
- **Package lists**: Use `with pkgs;` pattern, alphabetical ordering, group by category
- **Conditionals**: Use `pkgs.stdenv.isLinux`/`pkgs.stdenv.isDarwin` for platform detection
- **Helper functions**: Define in `let...in` blocks with descriptive names (see `mkNixosConfig` in flake.nix)
- **Attributes**: Use explicit attribute sets, avoid unnecessary nesting

## Configuration Structure
- **Hosts**: `hosts/{apollo,james,peter,toma-server}.nix` for host-specific configs
- **Profiles**: Reusable modules in `modules/*/profiles/` (base, desktop, development, mail)
- **Common**: Shared modules in `modules/common/` (base, fonts, nix)
- **Overlays**: Standard overlays (`self: super:`) in `overlays/`, compose with `//` operator in `overlays/default.nix`. Flake-input-dependent overlays (`inputs: self: super:`) in `flake-overlays/`
- **Secrets**: Managed via agenix in `secrets/` directory; decrypted secrets defined in profile modules
- **Flake outputs**: homeConfigurations, darwinConfigurations, nixosConfigurations

## Error Handling
- Always run `nix flake check` and `nix fmt .` before committing
- Test configurations with `nix build` before switching
- Use `nix eval` to check attribute existence before referencing
