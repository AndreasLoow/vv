// Monaco editor wrapper. Hand-written JS (like parser.mjs) so that ReScript
// only needs a few thin externals rather than bindings for Monaco's API.
//
// Imports are deliberately narrow: `editor.api` plus the one language
// definition, rather than the `monaco-editor` barrel, which would also pull
// in the TypeScript/CSS/HTML language services and their workers.
import * as monaco from 'monaco-editor/editor/editor.api';
import 'monaco-editor/languages/definitions/systemverilog/register';
import EditorWorker from 'monaco-editor/editor/editor.worker?worker';

self.MonacoEnvironment = {
  getWorker() {
    return new EditorWorker();
  }
};

export function createEditor(node, value, onChange) {
  const editor = monaco.editor.create(node, {
    value,
    // Registered by the import above; also covers plain `verilog`.
    language: 'systemverilog',
    // Follow the container, which is user-resizable via CSS.
    automaticLayout: true,
    minimap: { enabled: false },
    // `lineNumbers: off` alone still leaves the gutter reserved, so the two
    // width options below are needed to actually reclaim the space.
    lineNumbers: 'off',
    lineNumbersMinChars: 0,
    lineDecorationsWidth: 0,
    scrollBeyondLastLine: false,
    // Monaco's default is platform-dependent (12 on macOS, 14 elsewhere).
    // Pinning it to 14 keeps the editor consistent across platforms and
    // matches the .875em used by #code-render and the Output <pre>.
    fontSize: 14,
    tabSize: 2,
    renderLineHighlight: 'none'
  });

  editor.onDidChangeModelContent(() => onChange(editor.getValue()));

  return editor;
}

// Used when the template dropdown replaces the buffer, so the change comes
// from outside the editor rather than from typing.
export function setValue(editor, value) {
  if (editor.getValue() !== value) {
    editor.setValue(value);
  }
}

export function dispose(editor) {
  editor.dispose();
}
