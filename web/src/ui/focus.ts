// Moving about with a remote's arrows: the nearest thing that way gets the focus.

export interface Box {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

export type Direction = "up" | "down" | "left" | "right";

/** The gap between two spans; 0 when they overlap. */
function gap(a1: number, a2: number, b1: number, b2: number): number {
  return Math.max(0, Math.max(b1 - a2, a1 - b2));
}

/** Which of `boxes` is next from `from` that way; -1 when there is none. */
export function nearest(from: Box, boxes: Box[], direction: Direction): number {
  const flat = direction === "left" || direction === "right";
  const sign = direction === "left" || direction === "up" ? -1 : 1;
  const middle = (b: Box, horizontal: boolean) => (horizontal ? (b.left + b.right) / 2 : (b.top + b.bottom) / 2);
  let best = -1;
  let score = Infinity;
  for (let i = 0; i < boxes.length; i++) {
    const b = boxes[i] as Box;
    if ((middle(b, flat) - middle(from, flat)) * sign <= 1) continue;
    const ahead =
      direction === "left" ? from.left - b.right : direction === "right" ? b.left - from.right : direction === "up" ? from.top - b.bottom : b.top - from.bottom;
    const aside = flat ? gap(from.top, from.bottom, b.top, b.bottom) : gap(from.left, from.right, b.left, b.right);
    // Left and right stay in the row where they can; up and down take the next row.
    if (flat && aside > 0 && ahead < 0) continue;
    const off = Math.abs(middle(b, !flat) - middle(from, !flat));
    const value = Math.max(0, ahead) + aside * (flat ? 8 : 3) + off * 0.15;
    if (value < score) {
      score = value;
      best = i;
    }
  }
  return best;
}

const FOCUSABLE = "button, input, [tabindex]";

export function focusables(root: Element): HTMLElement[] {
  const all = root.querySelectorAll(FOCUSABLE);
  const out: HTMLElement[] = [];
  for (let i = 0; i < all.length; i++) {
    const el = all[i] as HTMLElement & { disabled?: boolean };
    if (el.disabled || el.getAttribute("tabindex") === "-1") continue;
    const box = el.getBoundingClientRect();
    if (box.width > 0 && box.height > 0) out.push(el);
  }
  return out;
}

/** Scrolls whatever holds `el` so it can be seen, with a little room around it. */
export function ensureVisible(el: Element): void {
  for (let parent = el.parentElement; parent; parent = parent.parentElement) {
    const across = parent.scrollWidth > parent.clientWidth + 1;
    const down = parent.scrollHeight > parent.clientHeight + 1;
    if (!/\bscroll\b/.test(parent.className) || (!across && !down)) continue;
    const box = el.getBoundingClientRect();
    const view = parent.getBoundingClientRect();
    if (down) {
      const room = Math.min(view.height * 0.18, Math.max(0, (view.height - box.height) / 2));
      if (box.top < view.top + room) parent.scrollTop -= view.top + room - box.top;
      else if (box.bottom > view.bottom - room) parent.scrollTop += box.bottom - (view.bottom - room);
    }
    if (across) {
      const room = Math.min(view.width * 0.08, Math.max(0, (view.width - box.width) / 2));
      if (box.left < view.left + room) parent.scrollLeft -= view.left + room - box.left;
      else if (box.right > view.right - room) parent.scrollLeft += box.right - (view.right - room);
    }
  }
}

export function focus(el: HTMLElement): void {
  el.focus();
  ensureVisible(el);
}

/** Moves the focus inside `root`; false when nothing is that way. */
export function moveFocus(root: Element, direction: Direction): boolean {
  const all = focusables(root);
  const now = document.activeElement as HTMLElement | null;
  if (!now || all.indexOf(now) < 0) {
    if (all[0]) focus(all[0]);
    return all.length > 0;
  }
  const others = all.filter((el) => el !== now);
  const found = nearest(
    now.getBoundingClientRect(),
    others.map((el) => el.getBoundingClientRect()),
    direction,
  );
  if (found < 0) return false;
  focus(others[found] as HTMLElement);
  return true;
}
