// Building the screen. Everything a server sends goes in as text or as an image address,
// never as markup.
import { ICONS } from "virtual:icons";
import { Key } from "../core/platform";

export type Child = Node | string | null | undefined | false;

export interface Props {
  class?: string;
  /** What a screen reader says. */
  label?: string;
  onClick?: (event: Event) => void;
  attrs?: { [name: string]: string };
}

/** An element that can be asked for its menu, or takes some keys itself. */
export interface Extras {
  encoreMenu?: () => void;
  encoreKey?: (key: Key) => boolean;
}

export function h<K extends keyof HTMLElementTagNameMap>(tag: K, props: Props = {}, children: Child[] = []): HTMLElementTagNameMap[K] {
  const el = document.createElement(tag);
  if (props.class) el.className = props.class;
  if (props.label) el.setAttribute("aria-label", props.label);
  const attrs = props.attrs || {};
  Object.keys(attrs).forEach((name) => el.setAttribute(name, attrs[name] as string));
  if (tag === "button" && !attrs.type) el.setAttribute("type", "button");
  if (props.onClick) el.addEventListener("click", props.onClick);
  // Old engines can't lay a button's own children out: they go in a span inside it.
  if (tag === "button") {
    const inner = document.createElement("span");
    inner.className = "in";
    el.appendChild(inner);
  }
  add(el, children);
  return el;
}

/** Where an element's children go. */
function inside(el: Node): Node {
  return el.nodeName === "BUTTON" && el.firstChild ? el.firstChild : el;
}

export function add(el: Node, children: Child[]): void {
  const into = inside(el);
  children.forEach((child) => {
    if (child === null || child === undefined || child === false) return;
    into.appendChild(typeof child === "string" ? document.createTextNode(child) : child);
  });
}

export function empty(el: Node): void {
  const from = inside(el);
  while (from.firstChild) from.removeChild(from.firstChild);
}

export function fill(el: Node, children: Child[]): void {
  empty(el);
  add(el, children);
}

const SVG = "http://www.w3.org/2000/svg";

export function icon(name: string): SVGSVGElement {
  const svg = document.createElementNS(SVG, "svg") as SVGSVGElement;
  // Material Symbols' grid; the spark alone is drawn on the older 24 one.
  svg.setAttribute("viewBox", name === "auto_awesome" ? "0 0 24 24" : "0 -960 960 960");
  svg.setAttribute("class", "icon icon-" + name);
  svg.setAttribute("aria-hidden", "true");
  svg.setAttribute("focusable", "false");
  const path = document.createElementNS(SVG, "path");
  path.setAttribute("d", ICONS[name] || "");
  svg.appendChild(path);
  return svg;
}

/** The Encore mark: a repeat sign on the accent. */
export function logo(): SVGSVGElement {
  const svg = document.createElementNS(SVG, "svg") as SVGSVGElement;
  svg.setAttribute("viewBox", "18 18 72 72");
  svg.setAttribute("class", "logo");
  svg.setAttribute("aria-hidden", "true");
  const ground = document.createElementNS(SVG, "rect");
  ground.setAttribute("x", "18");
  ground.setAttribute("y", "18");
  ground.setAttribute("width", "72");
  ground.setAttribute("height", "72");
  ground.setAttribute("rx", "22");
  ground.setAttribute("class", "logo-ground");
  const mark = document.createElementNS(SVG, "path");
  mark.setAttribute("d", ICONS.mark || "");
  mark.setAttribute("class", "logo-mark");
  svg.appendChild(ground);
  svg.appendChild(mark);
  return svg;
}

/** A square cover; a note shows where there is none. */
export function cover(src: string, extra: string = ""): HTMLElement {
  const box = h("div", { class: "cover " + extra }, [icon("music_note")]);
  if (src !== "") setCover(box, src);
  return box;
}

export function setCover(box: HTMLElement, src: string): void {
  const old = box.querySelector("img");
  if (old) {
    if (old.getAttribute("src") === src) return;
    box.removeChild(old);
  }
  if (src === "") return;
  const img = h("img", { attrs: { alt: "" } });
  img.addEventListener("error", () => {
    if (img.parentNode) img.parentNode.removeChild(img);
  });
  img.src = src;
  box.appendChild(img);
}

export function button(text: string, iconName: string, onClick: () => void, extra: string = "pill"): HTMLButtonElement {
  return h("button", { class: extra, onClick: onClick }, [iconName ? icon(iconName) : null, h("span", {}, [text])]);
}

export function iconButton(iconName: string, label: string, onClick: () => void, extra: string = "round"): HTMLButtonElement {
  return h("button", { class: extra, label: label, onClick: onClick, attrs: { title: label } }, [icon(iconName)]);
}

export function toggleClass(el: Element, name: string, on: boolean): void {
  const names = (el.getAttribute("class") || "").split(" ").filter((n) => n !== "" && n !== name);
  if (on) names.push(name);
  el.setAttribute("class", names.join(" "));
}

export function setMenu(el: HTMLElement, menu: () => void): void {
  (el as HTMLElement & Extras).encoreMenu = menu;
}

export function setKeys(el: HTMLElement, keys: (key: Key) => boolean): void {
  (el as HTMLElement & Extras).encoreKey = keys;
}

/** Whether `el` is somewhere inside `parent` (or is it). */
export function within(el: Node | null, parent: Node): boolean {
  for (let node = el; node; node = node.parentNode) if (node === parent) return true;
  return false;
}
