// What the web app's scripts publish on the page's global object (the last lines of api.js,
// replay.js, overlay.js and theme.js), so tsc checks the calls one script makes into another,
// plus the prefixed fullscreen APIs Safari still uses.

declare var VantageAPI: {
  request(path: string, body?: unknown, options?: { timeoutMs?: number }): Promise<any>;
  onSignedOut(handler: ((error: Error) => void) | null): void;
};

declare var VantageReplay: {
  sync(...args: any[]): any;
  time(): number;
  ready(): boolean;
  players(): { id: string; label: string; side: string }[];
  seek(t: number): void;
  play(on?: boolean): void;
  speed(value: number): void;
  view(name: string, animate?: boolean): void;
  choose(id: string | null): void;
  toggle(name: string, on: boolean): void;
  camera(state?: unknown): any;
  preset(name: string): any;
  [name: string]: (...args: any[]) => any;
};

declare var VantageOverlay: Record<string, any>;

// replay.js announces the player picked in a game's 3D replay (id null when cleared), and app.js
// fills in the AI coach's player description with it.
interface WindowEventMap {
  "vantage:player-chosen": CustomEvent<{ sessionId: string; id: string | null; label: string }>;
}

interface Window {
  vantageTheme: {
    choices: readonly string[];
    get(): string;
    set(choice: string): void;
    [name: string]: unknown;
  };
}

interface Document {
  webkitExitFullscreen?: () => Promise<void> | void;
  webkitFullscreenElement?: Element | null;
}

interface HTMLElement {
  webkitRequestFullscreen?: () => Promise<void> | void;
}

interface HTMLVideoElement {
  webkitEnterFullscreen?: () => void;
  webkitDisplayingFullscreen?: boolean;
}

// The scripts query their own markup, where nearly every match is an HTML element, so a
// selector query defaults to HTMLElement instead of the DOM's bare Element. Pass a type argument
// in a JSDoc cast where a query matches SVG instead.
interface ParentNode {
  querySelector<E extends Element = HTMLElement>(selectors: string): E | null;
  querySelectorAll<E extends Element = HTMLElement>(selectors: string): NodeListOf<E>;
}

// The DOM turns any attribute value into a string; the scripts pass SVG coordinates as numbers.
interface Element {
  setAttribute(qualifiedName: string, value: string | number): void;
}
