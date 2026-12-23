{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.features.git-hooks;

  scanStaged = pkgs.writeShellScript "betterleaks-staged" (
    ''
      set -euo pipefail
      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      config="$work/config.toml"
      printf '[extend]\nuseDefault = true\n' >"$config"
      for candidate in .betterleaks.toml .gitleaks.toml; do
        if [ -f "$candidate" ]; then
          cp "$candidate" "$config"
          break
        fi
      done
      { echo; cat ${./betterleaks-unpaired.toml}; } >>"$config"
      args=(--config "$config" --redact --no-banner)
    ''
    + (
      if lib.versionAtLeast pkgs.betterleaks.version "2" then
        ''
          git diff --cached --no-ext-diff --no-textconv --no-color --src-prefix=a/ --dst-prefix=b/ |
            ${pkgs.betterleaks}/bin/betterleaks stdin --git-diff --validate=false --analyze=false "''${args[@]}"
        ''
      else
        ''
          ${pkgs.betterleaks}/bin/betterleaks git --pre-commit --staged --verbose "''${args[@]}" .
        ''
    )
  );
in
{
  imports = [
    (lib.mkRenamedOptionModule
      [ "features" "git-hooks" "gitleaks" ]
      [ "features" "git-hooks" "betterleaks" ]
    )
  ];

  options.features.git-hooks = {
    enable = lib.mkEnableOption "devenv git-hooks (pre-commit) integration.";

    nixfmt = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run nixfmt on .nix files at commit time.";
    };

    deadnix = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Detect unused bindings in .nix files (deadnix).";
    };

    statix = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Lint .nix files for anti-patterns (statix).";
    };

    endOfFileFixer = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Ensure files end with a single trailing newline.";
    };

    trailingWhitespace = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Strip trailing whitespace from text files.";
    };

    betterleaks = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Scan staged content for secrets with Betterleaks. Reads .betterleaks.toml, or .gitleaks.toml when that is the only config.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !cfg.betterleaks || lib.versionAtLeast (pkgs.betterleaks.version or "0") "1.10";
        message = "features.git-hooks.betterleaks needs Betterleaks 1.10 or later. Update the nixpkgs input.";
      }
    ];

    git-hooks.hooks = {
      nixfmt.enable = cfg.nixfmt;
      deadnix.enable = cfg.deadnix;
      statix.enable = cfg.statix;
      end-of-file-fixer.enable = cfg.endOfFileFixer;
      trim-trailing-whitespace.enable = cfg.trailingWhitespace;
    }
    // lib.optionalAttrs cfg.betterleaks {
      betterleaks = {
        enable = true;
        name = "betterleaks";
        description = "Detect secrets in staged content (Betterleaks).";
        entry = "${scanStaged}";
        language = "system";
        pass_filenames = false;
      };
    };
  };
}
