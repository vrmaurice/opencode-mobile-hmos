/** What the system covers, in vp. The app draws edge to edge, so views keep clear of these. */
@ObservedV2
export class WindowInsets {
  @Trace top: number = 0;
  @Trace bottom: number = 0;
  /** The keyboard's height. The page keeps its size, and what sits at the bottom moves up itself. */
  @Trace keyboard: number = 0;

  /** What covers the bottom right now. */
  get clearBottom(): number {
    return Math.max(this.keyboard, this.bottom);
  }
}

export const windowInsets: WindowInsets = new WindowInsets();
