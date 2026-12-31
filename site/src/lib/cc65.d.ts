// Only use the in-memory filesystem of the build-time WebAssembly tools.
declare module 'romdev-toolchain-cc65/wasm/ca65.js' {
  export default function createAssembler(): Promise<{
    FS: {
      writeFile(name: string, data: Uint8Array): void;
      readFile(name: string): Uint8Array<ArrayBuffer>;
    };
    callMain(args: string[]): number;
  }>;
}
declare module 'romdev-toolchain-cc65/wasm/ld65.js' {
  export { default } from 'romdev-toolchain-cc65/wasm/ca65.js';
}
