// ESLint for the repository's JavaScript: `npm run lint` (scripts/test.sh runs it too).
// Each directory is checked as what it is when it runs:
//   pipeline/vantage/web/*.js  classic browser scripts from index.html's <script> tags. They share
//                              the page's one global scope and talk only through the properties
//                              they set on it (globalThis.VantageAPI, VantageReplay,
//                              VantageOverlay, window.vantageTheme), so nothing else may become
//                              a global. app.js is the exception: it loads as an ES module
//                              (<script type="module">), which keeps its top-level names private.
//   site/*.js                  classic browser scripts; config.js hands script.js
//                              window.VANTAGE_CONFIG the same way.
//   dashboard/public/*.js      browser ES modules (<script type="module">).
//   dashboard/**/*.mjs         Node ES modules: the rollout server, its script and its tests.
//   pipeline/tests/web/*.cjs   Node CommonJS tests (node:test) that run web scripts in a vm context.
import js from "@eslint/js";
import { defineConfig, globalIgnores, includeIgnoreFile } from "eslint/config";
import globals from "globals";
import { join } from "node:path";

export default defineConfig([
  // What git ignores (.venv holds Python packages' own JavaScript), and a design prototype.
  includeIgnoreFile(join(import.meta.dirname, ".gitignore")),
  globalIgnores(["docs/camera-redesign/prototype.js"]),
  {
    linterOptions: {
      reportUnusedDisableDirectives: "error",
      reportUnusedInlineConfigs: "error",
    },
  },
  js.configs.recommended,
  {
    rules: {
      "array-callback-return": "error",
      "default-case-last": "error",
      // `== null` still covers null and undefined together.
      eqeqeq: ["error", "smart"],
      "no-constant-binary-expression": "error",
      "no-fallthrough": "error",
      "no-promise-executor-return": "error",
      "no-self-compare": "error",
      "no-template-curly-in-string": "error",
      "no-throw-literal": "error",
      "no-unmodified-loop-condition": "error",
      "no-unreachable-loop": "error",
      "no-unsafe-optional-chaining": "error",
      // A leading underscore marks a value left unused on purpose.
      "no-unused-vars": [
        "error",
        {
          args: "after-used",
          caughtErrors: "all",
          argsIgnorePattern: "^_",
          caughtErrorsIgnorePattern: "^_",
          destructuredArrayIgnorePattern: "^_",
          varsIgnorePattern: "^_",
        },
      ],
      // Function declarations are hoisted, so files can read top-down.
      "no-use-before-define": ["error", { functions: false }],
      "no-var": "error",
      "prefer-const": "error",
      radix: "error",
    },
  },
  {
    files: ["pipeline/vantage/web/**/*.js", "site/**/*.js"],
    languageOptions: { sourceType: "script", globals: globals.browser },
    // Top-level const and let are shared with the page's other scripts too.
    rules: { "no-implicit-globals": ["error", { lexicalBindings: true }] },
  },
  {
    files: ["pipeline/vantage/web/app.js"],
    languageOptions: { sourceType: "module" },
  },
  {
    files: ["dashboard/public/**/*.js"],
    languageOptions: { sourceType: "module", globals: globals.browser },
  },
  {
    files: ["**/*.mjs"],
    languageOptions: { sourceType: "module", globals: globals.node },
  },
  {
    files: ["**/*.cjs"],
    languageOptions: { sourceType: "commonjs", globals: globals.node },
  },
]);
