// The volume of a browser's player: mute and a slider. (A TV's remote sets its own, and
// iPhones and iPads keep the volume to their buttons, where this stays hidden.)
import { Context } from "./app";
import { fill, h, icon, iconButton } from "./dom";

export interface VolumeControl {
  el: HTMLElement;
  destroy(): void;
}

/** Whether this browser lets a page set the volume. */
function settable(): boolean {
  const apple = /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
  return !apple;
}

export function volumeControl(ctx: Context, extra: string = ""): VolumeControl {
  const player = ctx.player;
  const mute = iconButton("volume_up", "Mute", () => player.toggleMute(), "round small mute");
  const slider = h("input", { label: "Volume", attrs: { type: "range", min: "0", max: "100", step: "1" } });
  const el = h("div", { class: "volume " + extra + (settable() ? "" : " fixed") }, [mute, slider]);
  let silent: boolean | null = null;
  const draw = () => {
    const off = player.muted() || player.volume() === 0;
    const value = String(Math.round((player.muted() ? 0 : player.volume()) * 100));
    if (slider.value !== value) slider.value = value;
    slider.setAttribute("aria-valuetext", value + " percent");
    if (silent === off) return;
    silent = off;
    fill(mute, [icon(off ? "volume_off" : "volume_up")]);
    mute.setAttribute("aria-label", off ? "Unmute" : "Mute");
    mute.setAttribute("title", off ? "Unmute" : "Mute");
  };
  const moved = () => player.setVolume(Number(slider.value) / 100);
  slider.addEventListener("input", moved);
  slider.addEventListener("change", moved);
  const stop = player.subscribe((change) => {
    if (change === "volume") draw();
  });
  draw();
  return { el: el, destroy: stop };
}
