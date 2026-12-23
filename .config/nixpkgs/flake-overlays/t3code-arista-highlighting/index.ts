// @ts-nocheck
export * from "virtual:arista-real-pierre-highlights";
import * as realHighlights from "virtual:arista-real-pierre-highlights";
import { createHighlighterCoreSync } from "virtual:arista-shiki-core";
import { createJavaScriptRegexEngine } from "virtual:arista-shiki-engine-javascript";

import arexGrammar from "./arex.tmLanguage.json";
import tacGrammar from "./tac.tmLanguage.json";

const LANG_ALIASES: Record<string, string> = {
  tac: "tac",
  arex: "arex",
  arx: "arex",
};

const SCOPE_TO_SYNTAX: ReadonlyArray<readonly [string, string]> = [
  ["comment", "comment"],
  ["punctuation.definition.comment", "comment"],
  ["constant.character.escape", "string.escape"],
  ["punctuation.definition.string", "string"],
  ["string", "string"],
  ["constant.character", "string"],
  ["constant.numeric", "number"],
  ["constant.language", "constant"],
  ["keyword.control.import", "keyword.import"],
  ["keyword.control", "keyword.control"],
  ["keyword.declaration", "keyword.declaration"],
  ["keyword.operator", "keyword.operator"],
  ["keyword.other.property", "attribute"],
  ["keyword.other.pragma", "preproc"],
  ["keyword.other", "keyword"],
  ["keyword", "keyword"],
  ["meta.preprocessor", "preproc"],
  ["storage.type.primitive", "type.builtin"],
  ["storage.type", "keyword.declaration"],
  ["storage.modifier", "keyword.declaration"],
  ["storage.function.primitive", "function"],
  ["storage.macro", "attribute"],
  ["support.type", "type.builtin"],
  ["support.function", "function"],
  ["entity.name.enum", "enum"],
  ["entity.name.namespace", "namespace"],
  ["entity.name.function.constructor", "constructor"],
  ["entity.name.function.member", "function.method"],
  ["entity.name.function", "function"],
  ["entity.name.type", "type"],
  ["entity.name.union", "type"],
  ["entity.other.inherited-class", "type"],
  ["variable.language", "variable.special"],
  ["variable.parameter", "variable.parameter"],
  ["variable.other.member.enum", "variant"],
  ["variable.other.member", "property"],
  ["variable.other", "variable"],
  ["variable", "variable"],
  ["punctuation.accessor", "punctuation.delimiter"],
  ["punctuation.separator", "punctuation.delimiter"],
  ["punctuation.terminator", "punctuation.delimiter"],
  ["punctuation", "punctuation"],
  ["invalid.illegal", "diff.minus"],
  ["invalid.deprecated", "hint"],
];

const decoder = new TextDecoder("utf-8", { ignoreBOM: true });
const themeCache = new WeakMap();
let shiki;

function resolveCustom(lang) {
  return LANG_ALIASES[String(lang).toLowerCase()];
}

function getGrammar(langId) {
  shiki ??= createHighlighterCoreSync({
    langs: [
      { ...tacGrammar, name: "tac" },
      { ...arexGrammar, name: "arex" },
    ],
    themes: [],
    engine: createJavaScriptRegexEngine(),
  });
  return shiki.getLanguage(langId);
}

function syntaxForScopes(scopes, content) {
  for (let i = scopes.length - 1; i >= 0; i--) {
    const scope = scopes[i];
    for (const [prefix, syntax] of SCOPE_TO_SYNTAX) {
      if (scope === prefix || (scope.startsWith(prefix) && scope.charCodeAt(prefix.length) === 46)) {
        if (prefix === "constant.language" && (content === "true" || content === "false")) return "boolean";
        return syntax;
      }
    }
  }
  return "";
}

function standardTokenType(syntax) {
  if (syntax === "comment" || syntax.startsWith("comment.")) return 1;
  if (syntax === "string" || syntax.startsWith("string.")) return 2;
  return 0;
}

function normalizeColor(color) {
  if (typeof color !== "string") return undefined;
  const trimmed = color.trim().toLowerCase();
  if (!trimmed || trimmed === "#00000000") return undefined;
  if (trimmed.startsWith("#") && trimmed.length === 9 && trimmed.endsWith("ff")) return trimmed.slice(0, 7);
  return trimmed;
}

function prepareTheme(options) {
  const theme = options.theme ?? options.themes?.dark ?? options.themes?.light ?? Object.values(options.themes ?? {})[0];
  if (!theme || typeof theme !== "object") throw new TypeError("expected a Zed theme object");
  const cached = themeCache.get(theme);
  if (cached) return cached;

  const style = theme.style ?? {};
  const syntax = style.syntax ?? {};
  const fg = normalizeColor(style["editor.foreground"] ?? style.text ?? style.foreground);
  const bg = normalizeColor(style["editor.background"] ?? style.background);
  const resolved = new Map();

  const prepared = {
    name: theme.name,
    fg,
    bg,
    styleOf(name) {
      if (!name) return undefined;
      if (resolved.has(name)) return resolved.get(name);
      let settings;
      for (let key = name; key !== ""; ) {
        const entry = syntax[key];
        if (typeof entry === "string") {
          settings = { ...settings, color: entry };
          break;
        }
        if (entry && typeof entry === "object") {
          settings ??= entry;
          if (entry.color != null) {
            settings = { ...settings, color: entry.color };
            break;
          }
        }
        const dot = key.lastIndexOf(".");
        key = dot < 0 ? "" : key.slice(0, dot);
      }
      const italic = settings?.font_style === "italic";
      const weight =
        settings?.font_weight != null && settings.font_weight >= 100 && settings.font_weight <= 900
          ? Math.round(settings.font_weight / 100) * 100
          : 0;
      const color = normalizeColor(settings?.color) ?? (italic || weight !== 0 ? fg : undefined);
      const result = color !== undefined || italic || weight !== 0 ? { color, italic, weight } : undefined;
      resolved.set(name, result);
      return result;
    },
  };
  themeCache.set(theme, prepared);
  return prepared;
}

function spanToToken(lineText, span, theme, offsetBase) {
  const style = theme.styleOf(span.syntax);
  const token = {
    content: lineText.slice(span.start, span.end),
    offset: span.start + offsetBase,
    color: style?.color ?? theme.fg,
    fontStyle: (style?.italic ? 1 : 0) | ((style?.weight ?? 0) >= 600 ? 2 : 0),
  };
  const type = standardTokenType(span.syntax);
  if (type !== 0) token.type = type;
  return token;
}

function tokenizeLineToSpans(grammar, lineText, prevState, maxLineLength) {
  if (lineText.length === 0) return { spans: [], ruleStack: prevState };
  if (maxLineLength > 0 && lineText.length >= maxLineLength) {
    return { spans: [{ start: 0, end: lineText.length, syntax: "" }], ruleStack: prevState };
  }
  const { tokens, ruleStack } = grammar.tokenizeLine(lineText, prevState);
  const spans = [];
  for (const tok of tokens) {
    const start = Math.max(0, tok.startIndex);
    const end = Math.min(lineText.length, tok.endIndex);
    if (end <= start) continue;
    const syntax = syntaxForScopes(tok.scopes, lineText.slice(start, end));
    const prev = spans[spans.length - 1];
    if (prev && prev.syntax === syntax && prev.end === start) prev.end = end;
    else spans.push({ start, end, syntax });
  }
  return { spans, ruleStack };
}

function splitLines(text) {
  const entries = [];
  let start = 0;
  for (let i = 0; i < text.length; i++) {
    const ch = text.charCodeAt(i);
    if (ch === 13) {
      const crlf = text.charCodeAt(i + 1) === 10;
      entries.push({ text: text.slice(start, i), eol: crlf ? "\r\n" : "\r", state: null, spans: undefined, dirty: true });
      if (crlf) i++;
      start = i + 1;
    } else if (ch === 10) {
      entries.push({ text: text.slice(start, i), eol: "\n", state: null, spans: undefined, dirty: true });
      start = i + 1;
    }
  }
  entries.push({ text: text.slice(start), eol: "", state: null, spans: undefined, dirty: true });
  return entries;
}

function statesEqual(a, b) {
  return a === b || (a != null && b != null && a.equals(b));
}

class TextMateLiveTokenizer {
  #grammar;
  #theme;
  #maxLineLength;
  #onDeferTokenize;
  #entries = [];
  #disposed = false;

  constructor(grammar, options) {
    this.#grammar = grammar;
    this.#theme = prepareTheme(options);
    this.#maxLineLength = options.tokenizeMaxLineLength ?? 0;
    this.#onDeferTokenize = options.onDeferTokenize;
    this.#entries = splitLines(options.code ?? "");
    if (options.renderRange === undefined) this.#tokenizeRange(0, this.#entries.length, false);
    else if (options.renderRange[1] > 0) this.#tokenizeRange(0, options.renderRange[1], false);
  }

  #firstDirtyUpTo(line) {
    for (let i = 0; i < line; i++) {
      if (this.#entries[i].dirty || this.#entries[i].spans === undefined) return i;
    }
    return line;
  }

  #tokenizeRange(startLine, endLine, collect) {
    const out = new Map();
    const limit = Math.min(endLine, this.#entries.length);
    for (let line = startLine; line < limit; line++) {
      const entry = this.#entries[line];
      if (!entry.dirty) continue;
      const prevState = line === 0 ? null : this.#entries[line - 1].state;
      const oldState = entry.state;
      const { spans, ruleStack } = tokenizeLineToSpans(this.#grammar, entry.text, prevState, this.#maxLineLength);
      entry.spans = spans;
      entry.state = ruleStack;
      entry.dirty = false;

      if (collect) {
        out.set(
          line,
          spans.length === 0
            ? [[0, entry.text.length > 0 ? (this.#theme.fg ?? "") : "", entry.text]]
            : spans.map((s) => [s.start, this.#theme.styleOf(s.syntax)?.color ?? this.#theme.fg ?? "", entry.text.slice(s.start, s.end)]),
        );
      }
      if (line + 1 < this.#entries.length && !statesEqual(oldState, ruleStack)) {
        this.#entries[line + 1].dirty = true;
      }
    }
    return out;
  }

  #tokenizeForRenderRange(startLine, minEnd, renderRange) {
    const lines = new Map();
    if (renderRange === undefined) {
      this.#tokenizeRange(startLine, this.#entries.length, false);
      return lines;
    }
    const [rangeStart, rangeEnd] = renderRange;
    for (const [line, tuples] of this.#tokenizeRange(startLine, Math.max(rangeEnd, minEnd), true)) {
      if (line >= rangeStart && line < rangeEnd) lines.set(line, tuples);
    }
    return lines;
  }

  get lineCount() {
    return this.#entries.length;
  }

  getLineLength(line) {
    if (line < 0 || line >= this.#entries.length) throw new RangeError(`line ${line} out of range`);
    return this.#entries[line].text.length;
  }

  getLineText(line) {
    if (line < 0 || line >= this.#entries.length) throw new RangeError(`line ${line} out of range`);
    return this.#entries[line].text;
  }

  getText() {
    return this.#entries.map((e) => e.text + e.eol).join("");
  }

  getLineTokens(line) {
    if (line < 0 || line >= this.#entries.length) throw new RangeError(`line ${line} out of range`);
    const entry = this.#entries[line];
    if (entry.dirty || entry.spans === undefined) this.#tokenizeRange(this.#firstDirtyUpTo(line), line + 1, false);

    const tokens = [];
    const bracketIgnoredRanges = [];
    for (const span of entry.spans ?? []) {
      tokens.push(spanToToken(entry.text, span, this.#theme, 0));
      if (standardTokenType(span.syntax) !== 0) {
        const last = bracketIgnoredRanges[bracketIgnoredRanges.length - 1];
        if (last && last[1] >= span.start) last[1] = span.end;
        else bracketIgnoredRanges.push([span.start, span.end]);
      }
    }
    if (tokens.length === 0 && entry.text.length > 0) {
      tokens.push(spanToToken(entry.text, { start: 0, end: entry.text.length, syntax: "" }, this.#theme, 0));
    }
    return { tokens, bracketIgnoredRanges };
  }

  applyEdits(edits, options) {
    const previousLineCount = this.#entries.length;
    if (edits.length === 0) {
      return { previousLineCount, lineCount: previousLineCount, lineChanges: [], lines: new Map() };
    }

    const sorted = [...edits].sort((a, b) =>
      a.range.start.line !== b.range.start.line
        ? a.range.start.line - b.range.start.line
        : a.range.start.character - b.range.start.character,
    );

    let minDirty = this.#entries.length;
    const rawChanges = [];
    for (let i = sorted.length - 1; i >= 0; i--) {
      const { start, end } = sorted[i].range;
      if (start.line < 0 || end.line >= this.#entries.length) throw new RangeError("edit range out of bounds");
      const prefix = this.#entries[start.line].text.slice(0, start.character);
      const suffix = this.#entries[end.line].text.slice(end.character);
      const inserted = splitLines(prefix + sorted[i].newText + suffix);
      const last = inserted[inserted.length - 1];
      last.eol = this.#entries[end.line].eol;
      last.state = this.#entries[end.line].state;

      this.#entries.splice(start.line, end.line - start.line + 1, ...inserted);
      minDirty = Math.min(minDirty, start.line);
      rawChanges.push({ oldStartLine: start.line, oldEndLine: end.line + 1, insertedLen: inserted.length });
    }

    rawChanges.reverse();
    let delta = 0;
    let maxChangedEnd = 0;
    const lineChanges = rawChanges.map(({ oldStartLine, oldEndLine, insertedLen }) => {
      const newStartLine = oldStartLine + delta;
      const newEndLine = newStartLine + insertedLen;
      delta += insertedLen - (oldEndLine - oldStartLine);
      maxChangedEnd = Math.max(maxChangedEnd, newEndLine);
      return { oldStartLine, oldEndLine, newStartLine, newEndLine };
    });

    const lines = this.#tokenizeForRenderRange(this.#firstDirtyUpTo(minDirty), maxChangedEnd, options?.renderRange);
    return { previousLineCount, lineCount: this.#entries.length, lineChanges, lines };
  }

  reset(code, options) {
    const previousLineCount = this.#entries.length;
    this.#entries = splitLines(code);
    const lines = this.#tokenizeForRenderRange(0, 0, options?.renderRange);
    return {
      previousLineCount,
      lineCount: this.#entries.length,
      lineChanges: [{ oldStartLine: 0, oldEndLine: previousLineCount, newStartLine: 0, newEndLine: this.#entries.length }],
      lines,
    };
  }

  flush(endLine) {
    if (this.#disposed) return;
    const limit = Math.min(endLine ?? this.#entries.length, this.#entries.length);
    const firstDirty = this.#entries.findIndex((entry, i) => i < limit && entry.dirty);
    if (firstDirty === -1) return;
    const delivered = this.#tokenizeRange(firstDirty, limit, true);
    if (delivered.size > 0) this.#onDeferTokenize?.(delivered);
  }

  pause() {}
  resume() {}
  dispose() {
    this.#disposed = true;
    this.#entries = [];
  }
}

export function isSupportedLanguage(lang) {
  return resolveCustom(lang) !== undefined || realHighlights.isSupportedLanguage(lang);
}

export function codeToTokens(input, options) {
  const customLang = resolveCustom(options.lang);
  if (customLang === undefined) return realHighlights.codeToTokens(input, options);

  const code = typeof input === "string" ? input : decoder.decode(input);
  const grammar = getGrammar(customLang);
  const theme = prepareTheme(options);
  const maxLineLength = options.tokenizeMaxLineLength ?? 0;

  const entries = splitLines(code);
  const tokens = new Array(entries.length);
  let state = null;
  let offset = 0;

  for (let i = 0; i < entries.length; i++) {
    const { text, eol } = entries[i];
    const { spans, ruleStack } = tokenizeLineToSpans(grammar, text, state, maxLineLength);
    state = ruleStack;
    tokens[i] = spans.map((span) => spanToToken(text, span, theme, offset));
    offset += text.length + eol.length;
  }

  return { tokens, fg: theme.fg, bg: theme.bg, themeName: theme.name };
}

export const LiveTokenizer = new Proxy(realHighlights.LiveTokenizer, {
  construct(Target, args, newTarget) {
    const customLang = args[0] != null ? resolveCustom(args[0].lang) : undefined;
    return customLang !== undefined
      ? new TextMateLiveTokenizer(getGrammar(customLang), args[0])
      : Reflect.construct(Target, args, newTarget);
  },
});
