// What the build puts in: which of the three players this is, its version and the icons.
declare const __TARGET__: "web" | "webos" | "tizen";
declare const __VERSION__: string;

declare module "virtual:icons" {
  /** Material Symbols path data, drawn in the box "0 -960 960 960". */
  export const ICONS: { [name: string]: string };
}
