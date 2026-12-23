inputs: _self: super: let
  inherit (super.stdenv.hostPlatform) isDarwin system;
in
  {
    t3code-arista = super.t3code.override {
      t3code-unwrapped = super.t3code.unwrapped.overrideAttrs (old: {
        postPatch =
          (old.postPatch or "")
          + ''
            mkdir -p apps/web/src/lib/aristaHighlighting
            cp ${./t3code-arista-highlighting/index.ts} apps/web/src/lib/aristaHighlighting/index.ts
            cp ${./t3code-arista-highlighting/vitePlugin.ts} apps/web/src/lib/aristaHighlighting/vitePlugin.ts
            cp ${super.arista-vscode-grammars}/syntaxes/tac.tmLanguage.json apps/web/src/lib/aristaHighlighting/tac.tmLanguage.json
            cp ${super.arista-vscode-grammars}/syntaxes/arex.tmLanguage.json apps/web/src/lib/aristaHighlighting/arex.tmLanguage.json

            substituteInPlace packages/client-runtime/src/highlightingExtensions.ts \
              --replace-fail 'setCustomExtension("xslt", "xml");' 'setCustomExtension("xslt", "xml");
            setCustomExtension("tin", "cpp");
            setCustomExtension("itin", "cpp");
            setCustomExtension("tac", "tac");
            setCustomExtension("arx", "arex");'

            substituteInPlace apps/web/src/composer-code-languages.ts \
              --replace-fail '{ id: "asm", label: msg("Assembly") },' '{ id: "arex", label: "AReX" },
              { id: "asm", label: msg("Assembly") },' \
              --replace-fail '{ id: "swift", label: "Swift" },' '{ id: "swift", label: "Swift" },
              { id: "tac", label: "TAC" },' \
              --replace-fail 'assembly: "asm",' 'arx: "arex",
              assembly: "asm",'

            substituteInPlace apps/web/vite.config.ts \
              --replace-fail 'import { desktopFrontendPlugin } from "./vite/desktopFrontend";' 'import { desktopFrontendPlugin } from "./vite/desktopFrontend";
            import { aristaHighlightsPlugin } from "./src/lib/aristaHighlighting/vitePlugin";' \
              --replace-fail '      wholeCjkFontsOnlyPlugin(),' '      wholeCjkFontsOnlyPlugin(),
                  aristaHighlightsPlugin(),' \
              --replace-fail 'worker: { format: "es", plugins: () => [wholeCjkFontsOnlyPlugin()] },' 'worker: { format: "es", plugins: () => [wholeCjkFontsOnlyPlugin(), aristaHighlightsPlugin()] },'
          '';
      });
    };
  }
  // super.lib.optionalAttrs isDarwin {
    zen-reviewboard = super.callPackage ../packages/zen-live-folders {
      zen = inputs.zen-browser.packages.${system}.beta;
    };
  }
