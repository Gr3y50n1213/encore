// A name on one line. One that doesn't fit holds for two seconds, glides to its end,
// holds, glides back, and so on; with reduced motion it ends in "..." instead. The line
// is always one line high, so nothing below it moves with the name.
import { h, toggleClass } from "./dom";
import { reducedMotion } from "./wave";

export interface Marquee {
  el: HTMLElement;
  set(text: string): void;
  /** Measures again (once on screen, or after a change of size). */
  check(): void;
  destroy(): void;
}

const HOLD_MS = 2000;

export function marquee<K extends keyof HTMLElementTagNameMap>(tag: K, cls: string): Marquee {
  const inner = h("span", {});
  const el = h(tag, { class: "marquee " + cls }, [inner]) as HTMLElement;
  let timer = 0;
  let far = 0;
  let wide = -1;

  const place = (x: number, seconds: number) => {
    const style = inner.style as CSSStyleDeclaration & { webkitTransition: string; webkitTransform: string };
    style.webkitTransition = seconds > 0 ? "-webkit-transform " + seconds + "s linear" : "none";
    style.transition = seconds > 0 ? "transform " + seconds + "s linear" : "none";
    style.webkitTransform = "translate(" + x + "px, 0)";
    style.transform = "translate(" + x + "px, 0)";
  };

  const go = (toEnd: boolean) => {
    // About 40 pixels a second on a computer, more where the letters are larger.
    const size = parseFloat(window.getComputedStyle(el).fontSize) || 20;
    const seconds = Math.max(1, far / Math.max(30, size * 1.6));
    timer = window.setTimeout(() => {
      place(toEnd ? -far : 0, seconds);
      timer = window.setTimeout(() => go(!toEnd), seconds * 1000);
    }, HOLD_MS);
  };

  const reset = () => {
    window.clearTimeout(timer);
    far = 0;
    place(0, 0);
  };

  const check = () => {
    const still = reducedMotion();
    toggleClass(el, "still", still);
    const width = el.clientWidth;
    if (width <= 0) return;
    const past = still ? 0 : inner.offsetWidth - width;
    const over = past > 1 ? past : 0;
    // Already as it should be: a glide under way is left alone.
    if (width === wide && over === far) return;
    reset();
    wide = width;
    far = over;
    toggleClass(el, "gliding", far > 0);
    if (far > 0) go(true);
  };

  window.addEventListener("resize", check);
  // The letters may arrive after the first measuring.
  // (Chromium 38 has `ready` as a function, with nothing to wait on.)
  const fonts = (document as unknown as { fonts?: { ready?: { then?: (run: () => void) => void } } }).fonts;
  if (fonts && fonts.ready && fonts.ready.then) fonts.ready.then(check);

  return {
    el: el,
    set: (text: string) => {
      if (inner.textContent !== text) {
        reset();
        wide = -1;
        inner.textContent = text;
        el.setAttribute("title", text);
      }
      check();
    },
    check: check,
    destroy: () => {
      reset();
      window.removeEventListener("resize", check);
    },
  };
}
