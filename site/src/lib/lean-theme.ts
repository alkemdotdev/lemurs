import { codeToTokens, type ThemeRegistration } from 'shiki';

// Highlight at build time. The reader needs no editor runtime or network request.
const ember: ThemeRegistration = {
  name: 'ember', type: 'dark',
  colors: { 'editor.background': '#211b19', 'editor.foreground': '#f2ddbf' },
  tokenColors: [
    { scope: 'comment', settings: { foreground: '#b5b0a0' } },
    { scope: ['keyword', 'storage'], settings: { foreground: '#fa997b' } },
    { scope: 'entity.name', settings: { foreground: '#f5c379' } },
    { scope: 'constant', settings: { foreground: '#98cbd1' } },
  ],
};

export async function leanTokens(text: string) {
  const { tokens } = await codeToTokens(text, { lang: 'lean4', theme: ember });
  if (tokens.map(row => row.map(t => t.content).join('')).join('\n') !== text) {
    throw new Error('Highlighting changed the Lean source.');
  }
  return tokens;
}
