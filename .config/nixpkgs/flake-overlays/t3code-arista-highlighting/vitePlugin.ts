import type { Plugin } from "vite-plus";

const VIRTUAL_TARGETS: Record<string, string> = {
  "virtual:arista-real-pierre-highlights": "@pierre/highlights",
  "virtual:arista-shiki-core": "shiki/core",
  "virtual:arista-shiki-engine-javascript": "shiki/engine/javascript",
};

export function aristaHighlightsPlugin(): Plugin {
  const wrapperPath = `${import.meta.dirname}/index.ts`;
  const fallbackImporter = `${import.meta.dirname}/../syntaxHighlighting.ts`;
  let pierreDiffsRef: string | undefined;

  return {
    name: "t3code:arista-highlights",
    enforce: "pre",
    async resolveId(source, importer) {
      const target = VIRTUAL_TARGETS[source];
      if (target) {
        if (!pierreDiffsRef) {
          pierreDiffsRef = (await this.resolve("@pierre/diffs", fallbackImporter, { skipSelf: true }))?.id;
        }
        return pierreDiffsRef ? this.resolve(target, pierreDiffsRef, { skipSelf: true }) : null;
      }
      if (source === "@pierre/highlights" && importer && importer !== wrapperPath) {
        pierreDiffsRef ??= importer;
        return wrapperPath;
      }
      return null;
    },
  };
}
