// The transcript list. How it follows and holds its place was worked out in spike 1; the reasons are
// in docs/port-plan.md.
import { Motion } from 'core';
import { TranscriptModel, TranscriptRow } from './TranscriptModel';
import { TranscriptRowView } from './TranscriptRows';

/** Rows left to glide over on a jump; anything further is skipped, so nothing far away is laid out. */
const GLIDE = 10;
/** After a row's own opening, when its height is final, in ms. */
const OPENED = 270;

@ComponentV2
export struct TranscriptView {
  @Require @Param model: TranscriptModel;
  /** Room for the glass header and composer, which the list scrolls beneath. */
  @Param topInset: number = 0;
  @Param bottomInset: number = 0;
  /** Each change scrolls to the end and follows again. */
  @Param jumpRequests: number = 0;
  @Event onFollowingChange: (following: boolean) => void = () => {
  };
  @Event onReachTop: () => void = () => {
  };
  @Event onRetry: (id: string) => void = () => {
  };
  @Event onCopy: (text: string) => void = () => {
  };
  @Event onDragged: () => void = () => {
  };
  private scroller: ListScroller = new ListScroller();
  private following: boolean = true;
  private forward: boolean = false;
  /** From a finger or its fling until the list rests, bounce included. */
  private moving: boolean = false;
  private lastShown: number = 0;
  private listHeight: number = 0;

  @Monitor('model.revision', 'bottomInset')
  onContentChanged(): void {
    this.follow();
  }

  @Monitor('jumpRequests')
  onJump(): void {
    const last = this.model.totalCount() - 1;
    if (last < 0 || Motion.isReduced || this.scroller.isAtEnd()) {
      this.moving = false;
      this.setFollowing(true);
      this.follow();
      return;
    }
    if (this.lastShown < last - GLIDE) {
      this.scroller.scrollToIndex(last - GLIDE, false, ScrollAlign.END);
    }
    this.setFollowing(true);
    // New words wait for the glide to land.
    this.moving = true;
    this.scroller.scrollToIndex(last, true, ScrollAlign.END);
  }

  private setFollowing(following: boolean): void {
    if (this.following !== following) {
      this.following = following;
      this.onFollowingChange(following);
    }
  }

  private follow(): void {
    const last = this.model.totalCount() - 1;
    // Jumping to the end would cut a fling short; it follows once it rests.
    if (this.following && last >= 0 && !this.moving) {
      this.scroller.scrollEdge(Edge.Bottom, { velocity: 0 });
      this.scroller.scrollToIndex(last, false, ScrollAlign.END);
    }
  }

  /** Brings what a row just opened out from under the composer, keeping the row's own top on screen. */
  private reveal(row: TranscriptRow): void {
    setTimeout(() => {
      const index = this.model.indexOf(row);
      if (index < 0 || this.moving) {
        return;
      }
      const place = this.scroller.getItemRect(index);
      const hidden = place.y + place.height - (this.listHeight - this.bottomInset);
      const last = this.model.totalCount() - 1;
      const end = this.scroller.getItemRect(last);
      const below = end.y + end.height - (this.listHeight - this.bottomInset);
      if (this.following && end.height > 0 && below > 0 && below <= place.y - this.topInset) {
        // There's room for everything after it too.
        this.scroller.scrollToIndex(last, !Motion.isReduced, ScrollAlign.END);
        return;
      }
      if (place.height === 0 || hidden <= 0) {
        return;
      }
      // By row: a list only estimates offsets. A row too tall to fit starts at the top.
      const fits = place.height <= this.listHeight - this.topInset - this.bottomInset;
      if (!fits) {
        this.setFollowing(false);
      }
      this.scroller.scrollToIndex(index, !Motion.isReduced, fits ? ScrollAlign.END : ScrollAlign.START);
    }, OPENED);
  }

  build() {
    List({ scroller: this.scroller, initialIndex: Math.max(0, this.model.totalCount() - 1) }) {
      LazyForEach(this.model, (row: TranscriptRow) => {
        ListItem() {
          TranscriptRowView({
            row: row,
            onOpened: () => this.reveal(row),
            onRetry: (id: string) => this.onRetry(id),
            onCopy: (text: string) => this.onCopy(text)
          })
        }
        .width('100%')
      }, (row: TranscriptRow) => row.id)
    }
    .width('100%')
    .height('100%')
    .alignListItem(ListItemAlign.Center)
    .cachedCount(6)
    .contentStartOffset(this.topInset)
    .contentEndOffset(this.bottomInset)
    .maintainVisibleContentPosition(true)
    .scrollBar(BarState.Auto)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .fadingEdge(false)
    .clip(false)
    .onAreaChange((_before: Area, area: Area) => {
      this.listHeight = area.height as number;
    })
    .onAppear(() => {
      // The last session may have been left scrolled up.
      this.onFollowingChange(true);
      this.follow();
    })
    .onScrollIndex((start: number, end: number) => {
      this.lastShown = end;
      // Early enough that a fling up rarely meets the top before the older rows are in.
      if (!this.following && start < 15) {
        this.onReachTop();
      }
    })
    .onReachStart(() => {
      if (!this.following) {
        this.onReachTop();
      }
    })
    .onWillScroll((offset: number, _state: ScrollState, source: ScrollSource) => {
      if (source === ScrollSource.DRAG || source === ScrollSource.FLING) {
        this.moving = true;
      }
      if (offset !== 0 && (source === ScrollSource.DRAG || source === ScrollSource.FLING)) {
        this.forward = offset > 0;
      }
      if (source === ScrollSource.DRAG && offset < 0) {
        this.setFollowing(false);
        this.onDragged();
      }
    })
    .onReachEnd(() => {
      if (this.forward) {
        this.setFollowing(true);
      }
    })
    .onScrollStop(() => {
      this.moving = false;
      if (this.scroller.isAtEnd()) {
        this.setFollowing(true);
      }
      this.follow();
    })
  }
}
