// The cover's colours behind Now Playing, as in the apps. The cover is drawn a few pixels
// wide and stretched over the screen, which washes it into soft colour. It is only drawn,
// never read back, so it needs nothing from the server and works on old TV engines.
import { h, toggleClass } from "./dom";

export interface Backdrop {
  el: HTMLElement;
  set(src: string): void;
}

export function backdrop(): Backdrop {
  const canvas = h("canvas", { attrs: { width: "32", height: "32" } });
  const el = h("div", { class: "backdrop", attrs: { "aria-hidden": "true" } }, [canvas]);
  let wanted = "";
  return {
    el: el,
    set: (src: string) => {
      if (src === wanted) return;
      wanted = src;
      toggleClass(el, "on", false);
      if (src === "") return;
      const image = new Image();
      image.onload = () => {
        const to = canvas.getContext("2d");
        const small = document.createElement("canvas");
        small.width = small.height = 4;
        const from = small.getContext("2d");
        // Another song meanwhile.
        if (src !== wanted || !to || !from) return;
        from.drawImage(image, 0, 0, 4, 4);
        to.clearRect(0, 0, 32, 32);
        to.drawImage(small, 0, 0, 32, 32);
        toggleClass(el, "on", true);
      };
      image.src = src;
    },
  };
}
