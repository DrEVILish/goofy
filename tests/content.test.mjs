import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const contentScript = fs.readFileSync(
  path.join(__dirname, "../goofy/content.js"),
  "utf8",
);

function createFakeEnvironment({
  origin = "https://www.facebook.com",
  inboxSelected = true,
  tablistPresent = true,
  threads = [],
  gridPresent = true,
  newMessageLinkPresent = false,
  searchInputPresent = false,
  hasWebkit = true,
  surfaceElements = null,
  allElements = null,
  documentElement = null,
  body = {},
  computedStyles = null,
  prefersDark = true,
  enableMatchMedia = false,
  markedHeaders = null,
  markedLightboxControls = null,
  contains = null,
  enableEvents = false,
  enableWindowEvents = false,
  hidden = false,
  readyState = undefined,
} = {}) {
  const messages = [];
  const observers = [];
  const resizeObservers = [];
  const intervals = [];
  const timeouts = [];
  const mediaListeners = [];
  const docListeners = [];
  const windowListeners = [];
  let selectionClearedCount = 0;
  let nextTimerId = 1;
  let currentInboxSelected = inboxSelected;
  let currentTablistPresent = tablistPresent;
  let currentThreads = threads;
  let currentGridPresent = gridPresent;
  let currentNewMessageLinkPresent = newMessageLinkPresent;
  let currentSearchInputPresent = searchInputPresent;
  let currentPrefersDark = prefersDark;
  let currentHidden = hidden;
  let currentReadyState = readyState;
  let newMessageClicked = false;
  let searchClicked = false;
  let searchFocused = false;
  const gridElement = { id: "grid" };

  const makeLink = (t) => {
    let clicked = false;
    t._clicked = () => clicked;
    return {
      getAttribute(attr) {
        return attr === "href" ? t.href : null;
      },
      click() {
        clicked = true;
      },
      querySelector(sel) {
        if (sel === "span.xlyipyv") {
          return t.name == null ? null : { textContent: t.name };
        }
        if (sel === "div.xi81zsa span") {
          if (t.noXi81zsa) return null;
          return t.snippetNode ?? {
            childNodes: [{ nodeType: 3, textContent: t.snippet ?? "" }],
          };
        }
        if (sel === '[role="button"] .x1spa7qu') {
          return t.unread ? {} : null;
        }
        if (sel === "svg.x14rh7hd") {
          return t.muted ? {} : null;
        }
        return null;
      },
      querySelectorAll(sel) {
        if (sel === "span.xlyipyv") {
          const titleNode = t.name == null ? null : { textContent: t.name };
          if (t.noXi81zsa) {
            const snippetNode = t.snippetNode ?? {
              childNodes: [{ nodeType: 3, textContent: t.snippet ?? "" }],
            };
            return [titleNode ?? { textContent: "" }, snippetNode];
          }
          return titleNode ? [titleNode] : [];
        }
        return [];
      },
    };
  };

  const document = {
    body,
    get hidden() {
      return currentHidden;
    },
    get readyState() {
      return currentReadyState;
    },
    ...(documentElement ? { documentElement } : {}),
    ...(enableEvents
      ? {
          addEventListener(type, fn, capture) {
            docListeners.push({ type, fn, capture: Boolean(capture) });
          },
          removeEventListener(type, fn, capture) {
            const idx = docListeners.findIndex(
              (l) =>
                l.type === type &&
                l.fn === fn &&
                l.capture === Boolean(capture),
            );
            if (idx >= 0) docListeners.splice(idx, 1);
          },
        }
      : {}),
    contains(el) {
      if (contains) return contains(el);
      return currentGridPresent && el === gridElement;
    },
    querySelector(sel) {
      if (surfaceElements && sel in surfaceElements) {
        return surfaceElements[sel];
      }
      if (sel === '[role="tablist"] [role="tab"]') {
        if (!currentTablistPresent) return null;
        return {
          getAttribute(attr) {
            return attr === "aria-selected"
              ? String(currentInboxSelected)
              : null;
          },
        };
      }
      if (sel === '[role="navigation"] [role="grid"]') {
        return currentGridPresent ? gridElement : null;
      }
      if (sel === 'a[href="/messages/new/"]') {
        if (allElements && sel in allElements) {
          return allElements[sel][0] ?? null;
        }
        return currentNewMessageLinkPresent
          ? {
              click() {
                newMessageClicked = true;
              },
            }
          : null;
      }
      if (sel === '[role="navigation"] input[type="search"]') {
        return currentSearchInputPresent
          ? {
              click() {
                searchClicked = true;
              },
              focus() {
                searchFocused = true;
              },
            }
          : null;
      }
      return null;
    },
    querySelectorAll(sel) {
      if (allElements && sel in allElements) {
        return allElements[sel];
      }
      if (sel === '[data-goofy-header="true"]') {
        return markedHeaders ? markedHeaders() : [];
      }
      if (sel === '[data-goofy-lightbox-control="true"]') {
        return markedLightboxControls ? markedLightboxControls() : [];
      }
      if (
        sel === 'a[href="/messages/new/"]' ||
        sel === '[role="navigation"] input[type="search"]'
      ) {
        const el = this.querySelector(sel);
        return el ? [el] : [];
      }
      if (sel === '[role="main"]' || sel === '[role="dialog"]') {
        if (surfaceElements && sel in surfaceElements) {
          return surfaceElements[sel] ? [surfaceElements[sel]] : [];
        }
        return [];
      }
      if (
        sel === '[role="navigation"] header' ||
        sel === '[role="navigation"] h1' ||
        sel === '[role="navigation"] h2' ||
        sel === '[role="navigation"] [role="heading"]'
      ) {
        if (surfaceElements && sel in surfaceElements) {
          return surfaceElements[sel] ? [surfaceElements[sel]] : [];
        }
        return [];
      }
      if (sel === '[role="navigation"]') {
        if (surfaceElements && sel in surfaceElements) {
          return surfaceElements[sel] ? [surfaceElements[sel]] : [];
        }
        return [];
      }
      if (sel === '[role="navigation"] [role="grid"]') {
        if (surfaceElements && sel in surfaceElements) {
          return surfaceElements[sel] ? [surfaceElements[sel]] : [];
        }
        return currentGridPresent ? [gridElement] : [];
      }
      if (sel === '[role="tablist"] [role="tab"]') {
        if (surfaceElements && sel in surfaceElements) {
          return surfaceElements[sel] ? [surfaceElements[sel]] : [];
        }
        if (!currentTablistPresent) return [];
        return [
          {
            getAttribute(attr) {
              return attr === "aria-selected"
                ? String(currentInboxSelected)
                : null;
            },
          },
        ];
      }
      if (sel === '[role="navigation"] [role="row"] [role="button"] .x1spa7qu') {
        return currentThreads.filter((t) => t.unread).map(() => ({}));
      }
      if (
        sel === '[role="navigation"] [role="row"] a' ||
        sel === "a[href]"
      ) {
        return currentThreads.map(makeLink);
      }
      throw new Error(`Unexpected selector: ${sel}`);
    },
  };

  class FakeMutationObserver {
    constructor(cb) {
      this.cb = cb;
      this.disconnected = false;
      this.observed = null;
      this.targets = [];
      observers.push(this);
    }
    observe(target, options) {
      this.observed = { target, options };
      this.targets.push({ target, options });
    }
    disconnect() {
      this.disconnected = true;
    }
    fire(records = []) {
      if (!this.disconnected) this.cb(records);
    }
  }

  class FakeResizeObserver {
    constructor(cb) {
      this.cb = cb;
      this.disconnected = false;
      this.targets = [];
      resizeObservers.push(this);
    }
    observe(target) {
      this.targets.push(target);
    }
    disconnect() {
      this.disconnected = true;
    }
    fire(entries = []) {
      if (!this.disconnected) this.cb(entries);
    }
  }

  const location = { origin, href: `${origin}/messages/` };
  const window = {
    __GOOFY_DISABLE_AUTO_INIT: true,
    location,
    getSelection() {
      return {
        removeAllRanges() {
          selectionClearedCount += 1;
        },
      };
    },
    ...(enableWindowEvents
      ? {
          addEventListener(type, fn, capture) {
            windowListeners.push({ type, fn, capture: Boolean(capture) });
          },
          removeEventListener(type, fn, capture) {
            const idx = windowListeners.findIndex(
              (l) =>
                l.type === type &&
                l.fn === fn &&
                l.capture === Boolean(capture),
            );
            if (idx >= 0) windowListeners.splice(idx, 1);
          },
        }
      : {}),
    ...(enableMatchMedia
      ? {
          matchMedia(query) {
            return {
              media: query,
              matches: currentPrefersDark,
              addEventListener(event, fn) {
                if (event === "change") mediaListeners.push(fn);
              },
              removeEventListener(event, fn) {
                if (event === "change") {
                  const idx = mediaListeners.indexOf(fn);
                  if (idx >= 0) mediaListeners.splice(idx, 1);
                }
              },
            };
          },
        }
      : {}),
    ...(hasWebkit
      ? {
          webkit: {
            messageHandlers: {
              goofy: {
                postMessage(msg) {
                  messages.push(JSON.parse(JSON.stringify(msg)));
                },
              },
            },
          },
        }
      : {}),
  };

  const context = vm.createContext({
    window,
    document,
    ...(computedStyles
      ? {
          getComputedStyle(el) {
            return typeof computedStyles === "function"
              ? computedStyles(el)
              : (computedStyles.get(el) ?? { backgroundColor: "transparent" });
          },
        }
      : {}),
    Node: { TEXT_NODE: 3, ELEMENT_NODE: 1 },
    MutationObserver: FakeMutationObserver,
    ResizeObserver: FakeResizeObserver,
    URL,
    console: { log() {} },
    setTimeout(fn, ms) {
      const id = nextTimerId++;
      timeouts.push({ id, fn, ms, cleared: false });
      return id;
    },
    clearTimeout(id) {
      const entry = timeouts.find((t) => t.id === id);
      if (entry) entry.cleared = true;
    },
    setInterval(fn, ms) {
      const id = nextTimerId++;
      intervals.push({ id, fn, ms, cleared: false });
      return id;
    },
    clearInterval(id) {
      const entry = intervals.find((t) => t.id === id);
      if (entry) entry.cleared = true;
    },
  });

  vm.runInContext(contentScript, context);

  return {
    goofy: window.__GOOFY,
    messages,
    observers,
    resizeObservers,
    location,
    timeouts,
    intervals,
    findGridObserver() {
      return observers.find(
        (o) => !o.disconnected && o.observed?.options?.characterData === true,
      );
    },
    findThemeObserver() {
      return observers.find(
        (o) =>
          !o.disconnected &&
          o.targets.length === 2 &&
          o.targets[0].target === documentElement &&
          o.targets[1].target === body,
      );
    },
    findRootAttrObserver() {
      return observers.find(
        (o) =>
          !o.disconnected &&
          o.targets.length === 1 &&
          o.targets[0].target === documentElement &&
          o.targets[0].options?.attributes === true,
      );
    },
    findStructuralObserver() {
      const root = body || documentElement;
      return observers.find(
        (o) =>
          !o.disconnected &&
          o.targets.some(
            (t) =>
              t.target === root &&
              t.options?.childList === true &&
              t.options?.subtree === true,
          ),
      );
    },
    triggerLifecycleChange(target = null) {
      for (const ro of [...resizeObservers]) {
        if (ro.disconnected) continue;
        if (!target || ro.targets.includes(target)) {
          ro.fire([]);
        }
      }
      for (const mo of [...observers]) {
        if (mo.disconnected) continue;
        if (
          mo.targets.some(
            (t) =>
              (!target || t.target === target) &&
              t.options?.attributes === true &&
              Array.isArray(t.options?.attributeFilter) &&
              t.options.attributeFilter.includes("hidden"),
          )
        ) {
          mo.fire([]);
        }
      }
    },
    triggerStructuralMutation(records = []) {
      const root = body || documentElement;
      for (const mo of [...observers]) {
        if (mo.disconnected) continue;
        if (
          mo.targets.some(
            (t) =>
              t.target === root &&
              t.options?.childList === true &&
              t.options?.subtree === true,
          )
        ) {
          mo.fire(records);
        }
      }
    },
    setInboxSelected(value) {
      currentInboxSelected = value;
    },
    setTablistPresent(value) {
      currentTablistPresent = value;
    },
    setThreads(nextThreads) {
      currentThreads = nextThreads;
    },
    setGridPresent(value) {
      currentGridPresent = value;
    },
    setNewMessageLinkPresent(value) {
      currentNewMessageLinkPresent = value;
    },
    setSearchInputPresent(value) {
      currentSearchInputPresent = value;
    },
    setHidden(value) {
      currentHidden = Boolean(value);
    },
    setReadyState(value) {
      currentReadyState = value;
    },
    getActionState() {
      return { newMessageClicked, searchClicked, searchFocused };
    },
    getMediaListenerCount() {
      return mediaListeners.length;
    },
    getDocListenerCount() {
      return docListeners.length;
    },
    getWindowListenerCount() {
      return windowListeners.length;
    },
    getSelectionClearedCount() {
      return selectionClearedCount;
    },
    dispatchDocEvent(type, event) {
      for (const l of [...docListeners]) {
        if (l.type === type) l.fn(event);
      }
    },
    dispatchWindowEvent(type, event = {}) {
      for (const l of [...windowListeners]) {
        if (l.type === type) l.fn(event);
      }
    },
    dispatchDocClick(target) {
      for (const l of [...docListeners]) {
        if (l.type === "click") l.fn({ target });
      }
    },
    triggerMediaChange(nextPrefersDark) {
      currentPrefersDark = nextPrefersDark;
      for (const listener of [...mediaListeners]) {
        listener({ matches: nextPrefersDark });
      }
    },
    flushTimeouts() {
      const pending = timeouts.splice(0).filter((t) => !t.cleared);
      for (const t of pending) t.fn();
    },
    runIntervals() {
      for (const i of [...intervals]) {
        if (!i.cleared) i.fn();
      }
    },
  };
}

function notifications(messages) {
  return messages.filter((m) => m.type === "notification");
}

function badges(messages) {
  return messages.filter((m) => m.type === "badge");
}

test("init enables characterData, debounces callbacks, and baselines snapshots on setup", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "old", unread: true },
    ],
  });

  const handle = env.goofy.init();
  assert.equal(env.intervals.length, 0);
  const gridObs = env.findGridObserver();
  assert.ok(gridObs, "expected active grid MutationObserver");
  assert.equal(gridObs.observed.options.characterData, true);
  // First setup silenced existing unread thread and recorded baseline
  assert.equal(notifications(env.messages).length, 0);
  assert.deepEqual(badges(env.messages), [{ type: "badge", count: 1 }]);

  // First new message at position 0 must notify immediately after debounce
  env.setThreads([
    { href: "/messages/t/2", name: "Bob", snippet: "hi!", unread: true },
    { href: "/messages/t/1", name: "Alice", snippet: "old", unread: true },
  ]);
  gridObs.fire();
  gridObs.fire();
  assert.equal(notifications(env.messages).length, 0);
  env.flushTimeouts();

  assert.deepEqual(notifications(env.messages), [
    {
      type: "notification",
      title: "Bob",
      body: "hi!",
      threadKey: "/messages/t/2",
    },
  ]);

  // Follow-up text-only snippet change on already-unread top chat notifies
  env.setThreads([
    { href: "/messages/t/2", name: "Bob", snippet: "second msg", unread: true },
    { href: "/messages/t/1", name: "Alice", snippet: "old", unread: true },
  ]);
  gridObs.fire();
  env.flushTimeouts();

  assert.equal(notifications(env.messages).length, 2);
  assert.equal(notifications(env.messages)[1].body, "second msg");

  handle.disconnect();
  assert.equal(env.observers.every((o) => o.disconnected), true);
  assert.equal(env.resizeObservers.every((o) => o.disconnected), true);
  assert.equal(env.intervals.length, 0);
});

test("muted threads and ignored prefixes do not notify", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Group", snippet: "old", unread: false, muted: true },
      { href: "/messages/t/2", name: "Carol", snippet: "old", unread: false },
      { href: "/messages/t/3", name: "Dave", snippet: "old", unread: false },
    ],
  });
  env.goofy.checkForNewMessages();

  env.setThreads([
    { href: "/messages/t/1", name: "Group", snippet: "noisy", unread: true, muted: true },
    { href: "/messages/t/2", name: "Carol", snippet: "You: hey", unread: true },
    { href: "/messages/t/3", name: "Dave", snippet: "You sent an attachment.", unread: true },
  ]);
  env.goofy.checkForNewMessages();

  assert.equal(notifications(env.messages).length, 0);
});

test("getTextWithImageAlts maps emojis and skips screen-reader spans", () => {
  const env = createFakeEnvironment();
  const makeEl = ({ tagName = "SPAN", classes = [], alt = "", childNodes = [] }) => ({
    nodeType: 1,
    tagName,
    alt,
    classList: { contains: (c) => classes.includes(c) },
    childNodes,
  });

  const node = makeEl({
    childNodes: [
      makeEl({ classes: ["x1i1rx1s"], childNodes: [{ nodeType: 3, textContent: "Unread: " }] }),
      { nodeType: 3, textContent: "Hello " },
      makeEl({ tagName: "IMG", alt: "(Y)" }),
      makeEl({ tagName: "IMG", alt: "❤" }),
      makeEl({ tagName: "IMG", alt: "😊" }),
    ],
  });

  assert.equal(env.goofy.getTextWithImageAlts(node), "Hello 👍❤️😊");
});

test("non-Inbox tabs suppress both badge updates and notifications", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "hi", unread: false },
    ],
  });
  env.goofy.checkForNewMessages();
  env.goofy.updateBadgeCount();
  assert.equal(badges(env.messages).length, 1);

  env.setInboxSelected(false);
  env.setThreads([
    { href: "/messages/t/archived", name: "Old Chat", snippet: "old unread", unread: true },
  ]);
  env.goofy.checkForNewMessages();
  env.goofy.updateBadgeCount();

  assert.equal(notifications(env.messages).length, 0);
  assert.equal(badges(env.messages).length, 1);
});

test("updateBadgeCount deduplicates identical badge counts", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "hi", unread: true },
    ],
  });

  env.goofy.updateBadgeCount();
  env.goofy.updateBadgeCount();
  assert.deepEqual(badges(env.messages), [{ type: "badge", count: 1 }]);

  env.setThreads([
    { href: "/messages/t/1", name: "Alice", snippet: "hi", unread: true },
    { href: "/messages/t/2", name: "Bob", snippet: "yo", unread: true },
  ]);
  env.goofy.updateBadgeCount();
  env.goofy.updateBadgeCount();
  assert.deepEqual(badges(env.messages), [
    { type: "badge", count: 1 },
    { type: "badge", count: 2 },
  ]);
});

test("navigateToThread clicks exact match with special chars and blocks unsafe targets", () => {
  const specialHref = '/messages/t/123" onerror="x\\y';
  const threads = [
    { href: specialHref, name: "Special", snippet: "hi", unread: false },
  ];
  const env = createFakeEnvironment({ threads });

  env.goofy.navigateToThread(specialHref);
  assert.equal(threads[0]._clicked(), true);

  // Relative /messages/ fallback without DOM match navigates safely
  env.goofy.navigateToThread("/messages/t/999/");
  assert.equal(env.location.href, "https://www.facebook.com/messages/t/999/");

  // Absolute same-origin /messages/ URL is allowed
  env.goofy.navigateToThread("https://www.facebook.com/messages/t/555/");
  assert.equal(env.location.href, "https://www.facebook.com/messages/t/555/");

  // Unsafe schemes, external origins, and non-/messages/ paths are ignored
  env.goofy.navigateToThread("javascript:alert(1)");
  assert.equal(env.location.href, "https://www.facebook.com/messages/t/555/");

  env.goofy.navigateToThread("https://evil.com/messages/t/1");
  assert.equal(env.location.href, "https://www.facebook.com/messages/t/555/");

  env.goofy.navigateToThread("/settings");
  assert.equal(env.location.href, "https://www.facebook.com/messages/t/555/");
});

test("observe re-attaches when the grid element is removed", () => {
  const env = createFakeEnvironment({
    threads: [{ href: "/messages/t/1", name: "Alice", snippet: "hi", unread: true }],
  });
  const handle = env.goofy.init();
  assert.equal(env.intervals.length, 0);
  const firstGridObs = env.findGridObserver();
  assert.ok(firstGridObs);

  env.setGridPresent(false);
  env.triggerLifecycleChange();
  assert.equal(firstGridObs.disconnected, true);
  assert.equal(env.goofy.threadSnapshots, null);
  assert.equal(env.goofy.lastBadgeCount, null);

  env.setGridPresent(true);
  env.flushTimeouts();
  const secondGridObs = env.findGridObserver();
  assert.ok(secondGridObs && secondGridObs !== firstGridObs);
  assert.deepEqual(badges(env.messages), [
    { type: "badge", count: 1 },
    { type: "badge", count: 1 },
  ]);

  handle.disconnect();
  assert.equal(env.observers.every((o) => o.disconnected), true);
  assert.equal(env.resizeObservers.every((o) => o.disconnected), true);
});

test("empty initial grid baselines on delayed first render before notifying on next message", () => {
  const env = createFakeEnvironment({ threads: [] });
  const handle = env.goofy.init();
  const gridObs = env.findGridObserver();
  assert.equal(env.goofy.threadSnapshots, null);
  assert.equal(notifications(env.messages).length, 0);

  // First render populates existing unread thread -> firstRun silences it
  env.setThreads([
    { href: "/messages/t/initial", name: "Alice", snippet: "old unread", unread: true },
  ]);
  gridObs.fire();
  env.flushTimeouts();
  assert.equal(notifications(env.messages).length, 0);
  assert.deepEqual(badges(env.messages), [
    { type: "badge", count: 0 },
    { type: "badge", count: 1 },
  ]);

  // Next mutation introduces a real new unread message -> notifies
  env.setThreads([
    { href: "/messages/t/new", name: "Bob", snippet: "new msg", unread: true },
    { href: "/messages/t/initial", name: "Alice", snippet: "old unread", unread: true },
  ]);
  gridObs.fire();
  env.flushTimeouts();
  assert.deepEqual(notifications(env.messages), [
    {
      type: "notification",
      title: "Bob",
      body: "new msg",
      threadKey: "/messages/t/new",
    },
  ]);

  handle.disconnect();
});

test("missing tablist suppresses badge updates and notifications", () => {
  const env = createFakeEnvironment({
    tablistPresent: false,
    threads: [
      { href: "/messages/t/req1", name: "Stranger", snippet: "hi", unread: true },
    ],
  });

  assert.equal(env.goofy.isInboxActive(), false);
  env.goofy.updateBadgeCount();
  env.goofy.checkForNewMessages();
  assert.equal(badges(env.messages).length, 0);
  assert.equal(notifications(env.messages).length, 0);
});

test("unread transition at non-zero index with missing name emits empty string title", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/0", name: "Alice", snippet: "top", unread: false },
      { href: "/messages/t/1", name: null, snippet: "before", unread: false },
    ],
  });
  env.goofy.checkForNewMessages();

  env.setThreads([
    { href: "/messages/t/0", name: "Alice", snippet: "top", unread: false },
    { href: "/messages/t/1", name: null, snippet: "after", unread: true },
  ]);
  env.goofy.checkForNewMessages();

  assert.deepEqual(notifications(env.messages), [
    {
      type: "notification",
      title: "",
      body: "after",
      threadKey: "/messages/t/1",
    },
  ]);
});

test("newMessage and focusSearch click DOM elements or fall back safely", () => {
  const envWithLink = createFakeEnvironment({
    newMessageLinkPresent: true,
    searchInputPresent: true,
  });
  envWithLink.goofy.newMessage();
  envWithLink.goofy.focusSearch();
  assert.deepEqual(envWithLink.getActionState(), {
    newMessageClicked: true,
    searchClicked: true,
    searchFocused: true,
  });

  const envFallback = createFakeEnvironment({
    newMessageLinkPresent: false,
    searchInputPresent: false,
  });
  envFallback.goofy.newMessage();
  assert.equal(envFallback.location.href, "/messages/new/");
  envFallback.goofy.focusSearch();
  assert.deepEqual(envFallback.getActionState(), {
    newMessageClicked: false,
    searchClicked: false,
    searchFocused: false,
  });
});

test("navigateToThread ignores protocol-relative, empty, null, and malformed URLs", () => {
  const env = createFakeEnvironment();
  const initialHref = env.location.href;

  env.goofy.navigateToThread("//evil.com/messages/t/1");
  assert.equal(env.location.href, initialHref);

  env.goofy.navigateToThread("");
  assert.equal(env.location.href, initialHref);

  env.goofy.navigateToThread(null);
  assert.equal(env.location.href, initialHref);

  env.goofy.navigateToThread("http://[::1");
  assert.equal(env.location.href, initialHref);
});

test("observe retries when grid is initially missing and baselines once mounted", () => {
  const env = createFakeEnvironment({
    gridPresent: false,
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "existing", unread: true },
    ],
  });
  const handle = env.goofy.init();
  assert.equal(env.findGridObserver(), undefined);
  assert.equal(env.timeouts.length, 1);

  env.setGridPresent(true);
  env.flushTimeouts();
  assert.ok(env.findGridObserver(), "grid observer attached after mount");
  assert.equal(notifications(env.messages).length, 0);
  assert.deepEqual(badges(env.messages), [{ type: "badge", count: 1 }]);

  handle.disconnect();
  assert.equal(env.observers.every((o) => o.disconnected), true);
});

test("getTextWithImageAlts returns empty string for null and undefined", () => {
  const env = createFakeEnvironment();
  assert.equal(env.goofy.getTextWithImageAlts(null), "");
  assert.equal(env.goofy.getTextWithImageAlts(undefined), "");
});

test("getTextWithImageAlts recurses nested elements, handles missing img alt, and ignores comments", () => {
  const env = createFakeEnvironment();
  const makeEl = ({ tagName = "SPAN", classes = [], alt, childNodes = [] }) => ({
    nodeType: 1,
    tagName,
    alt,
    classList: { contains: (c) => classes.includes(c) },
    childNodes,
  });

  const node = makeEl({
    tagName: "DIV",
    childNodes: [
      makeEl({
        tagName: "SPAN",
        childNodes: [
          makeEl({
            tagName: "SPAN",
            childNodes: [{ nodeType: 3, textContent: "Nested " }],
          }),
          makeEl({ tagName: "IMG", alt: "(Y)" }),
        ],
      }),
      makeEl({ tagName: "IMG" }),
      makeEl({ tagName: "IMG", alt: "" }),
      { nodeType: 8, textContent: "ignored comment" },
    ],
  });

  assert.equal(env.goofy.getTextWithImageAlts(node), "Nested 👍");
});

test("checkForNewMessages filters out rows with missing or empty href", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: null, name: "Null Link", snippet: "nope", unread: true },
      { href: "", name: "Empty Link", snippet: "nope", unread: true },
    ],
  });
  env.goofy.checkForNewMessages();
  assert.equal(env.goofy.threadSnapshots, null);
  assert.equal(notifications(env.messages).length, 0);

  // Mix valid row with invalid rows after baseline
  env.setThreads([
    { href: "/messages/t/ok", name: "Valid", snippet: "hi", unread: false },
  ]);
  env.goofy.checkForNewMessages();
  env.setThreads([
    { href: null, name: "Null Link", snippet: "nope", unread: true },
    { href: "", name: "Empty Link", snippet: "nope", unread: true },
    { href: "/messages/t/ok", name: "Valid", snippet: "hi", unread: false },
  ]);
  env.goofy.checkForNewMessages();
  assert.equal(env.goofy.threadSnapshots.size, 1);
  assert.equal(env.goofy.threadSnapshots.has(null), false);
  assert.equal(env.goofy.threadSnapshots.has(""), false);
  assert.equal(notifications(env.messages).length, 0);
});

test("checkForNewMessages does not duplicate notifications for unchanged unread snippet", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "initial", unread: false },
    ],
  });
  env.goofy.checkForNewMessages();

  env.setThreads([
    { href: "/messages/t/1", name: "Alice", snippet: "new!", unread: true },
  ]);
  env.goofy.checkForNewMessages();
  env.goofy.checkForNewMessages();
  env.goofy.checkForNewMessages();

  assert.equal(notifications(env.messages).length, 1);
});

test("checkForNewMessages re-notifies when unread becomes read and unread again with same snippet", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "ping", unread: true },
    ],
  });
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 0);

  env.setThreads([
    { href: "/messages/t/1", name: "Alice", snippet: "ping", unread: false },
  ]);
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 0);

  env.setThreads([
    { href: "/messages/t/1", name: "Alice", snippet: "ping", unread: true },
  ]);
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 1);
  assert.equal(notifications(env.messages)[0].body, "ping");
});

test("checkForNewMessages ignores unseen unread thread appearing at position > 0 after firstRun", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/top", name: "Top", snippet: "hi", unread: false },
    ],
  });
  env.goofy.checkForNewMessages();

  env.setThreads([
    { href: "/messages/t/top", name: "Top", snippet: "hi", unread: false },
    { href: "/messages/t/older", name: "Older", snippet: "scrolled in", unread: true },
  ]);
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 0);
});

test("checkForNewMessages suppresses self-sent You: message behind screen-reader span", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "old", unread: false },
    ],
  });
  env.goofy.checkForNewMessages();

  env.setThreads([
    {
      href: "/messages/t/1",
      name: "Alice",
      unread: true,
      snippetNode: {
        childNodes: [
          {
            nodeType: 1,
            tagName: "SPAN",
            classList: { contains: (c) => c === "x1i1rx1s" },
            childNodes: [{ nodeType: 3, textContent: "Unread: " }],
          },
          { nodeType: 3, textContent: "You: hey" },
        ],
      },
    },
  ]);
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 0);
});

test("checkForNewMessages handles empty thread list after snapshots exist without losing state", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "old", unread: false },
    ],
  });
  env.goofy.checkForNewMessages();
  assert.equal(env.goofy.threadSnapshots.size, 1);

  env.setThreads([]);
  env.goofy.checkForNewMessages();
  assert.equal(env.goofy.threadSnapshots.size, 1);

  env.setThreads([
    { href: "/messages/t/1", name: "Alice", snippet: "back", unread: true },
  ]);
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 1);
  assert.equal(notifications(env.messages)[0].body, "back");
});

test("observe disconnect cancels pending debounced callback", () => {
  const env = createFakeEnvironment({
    threads: [{ href: "/messages/t/1", name: "Alice", snippet: "old", unread: false }],
  });
  let calls = 0;
  const handle = env.goofy.observe(
    '[role="navigation"] [role="grid"]',
    () => {
      calls += 1;
    },
    { debounceMs: 200 },
  );

  env.observers[0].fire();
  assert.equal(calls, 0);
  handle.disconnect();
  env.flushTimeouts();
  assert.equal(calls, 0);
});

test("observe disconnect cancels pending retry timer when element is missing", () => {
  const env = createFakeEnvironment({ gridPresent: false });
  const handle = env.goofy.init();
  const observerCountBeforeDisconnect = env.observers.length;
  assert.equal(env.timeouts.length, 1);

  handle.disconnect();
  env.setGridPresent(true);
  env.flushTimeouts();
  assert.equal(env.observers.length, observerCountBeforeDisconnect);
  assert.equal(env.observers.every((o) => o.disconnected), true);
});

test("observe cancels pending debounced callback when observed element is removed", () => {
  const env = createFakeEnvironment({
    threads: [{ href: "/messages/t/1", name: "Alice", snippet: "old", unread: false }],
  });
  let calls = 0;
  const handle = env.goofy.observe(
    '[role="navigation"] [role="grid"]',
    () => {
      calls += 1;
    },
    { debounceMs: 200 },
  );

  env.observers[0].fire();
  env.setGridPresent(false);
  env.triggerLifecycleChange();
  env.flushTimeouts();
  assert.equal(calls, 0);
  handle.disconnect();
});

test("observe with debounceMs 0 invokes callback synchronously without scheduling timeout", () => {
  const env = createFakeEnvironment({
    threads: [{ href: "/messages/t/1", name: "Alice", snippet: "old", unread: false }],
  });
  let calls = 0;
  const handle = env.goofy.observe(
    '[role="navigation"] [role="grid"]',
    () => {
      calls += 1;
    },
    { debounceMs: 0 },
  );

  env.observers[0].fire();
  assert.equal(calls, 1);
  assert.equal(env.timeouts.length, 0);
  handle.disconnect();
});

test("postToNative does not throw when window.webkit is absent", () => {
  const env = createFakeEnvironment({ hasWebkit: false });
  assert.doesNotThrow(() => {
    env.goofy.postToNative({ type: "badge", count: 3 });
    env.goofy.log("no webkit bridge");
  });
});

test("navigateToThread rejects path traversal and /messages without slash, preserves query and hash", () => {
  const env = createFakeEnvironment();
  const initialHref = env.location.href;

  env.goofy.navigateToThread("/messages/../settings");
  assert.equal(env.location.href, initialHref);

  env.goofy.navigateToThread("/messages");
  assert.equal(env.location.href, initialHref);

  env.goofy.navigateToThread("/messages/t/123?foo=1#bar");
  assert.equal(env.location.href, "https://www.facebook.com/messages/t/123?foo=1#bar");
});

test("checkForNewMessages notifies for multiple simultaneous read->unread transitions and only pos 0 for unseen unread", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "old1", unread: false },
      { href: "/messages/t/2", name: "Bob", snippet: "old2", unread: false },
    ],
  });
  env.goofy.checkForNewMessages();

  env.setThreads([
    { href: "/messages/t/1", name: "Alice", snippet: "new1", unread: true },
    { href: "/messages/t/2", name: "Bob", snippet: "new2", unread: true },
  ]);
  env.goofy.checkForNewMessages();
  assert.deepEqual(
    notifications(env.messages).map((n) => n.threadKey),
    ["/messages/t/1", "/messages/t/2"],
  );

  // Now introduce two brand-new unseen unread threads simultaneously
  env.setThreads([
    { href: "/messages/t/3", name: "Carol", snippet: "hi3", unread: true },
    { href: "/messages/t/4", name: "Dave", snippet: "hi4", unread: true },
    { href: "/messages/t/1", name: "Alice", snippet: "new1", unread: true },
    { href: "/messages/t/2", name: "Bob", snippet: "new2", unread: true },
  ]);
  env.goofy.checkForNewMessages();
  assert.deepEqual(
    notifications(env.messages).map((n) => n.threadKey),
    ["/messages/t/1", "/messages/t/2", "/messages/t/3"],
  );
});

test("checkForNewMessages suppresses attachment prefix behind screen-reader span but notifies non-prefix You:", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "old", unread: false },
      { href: "/messages/t/2", name: "Bob", snippet: "old", unread: false },
    ],
  });
  env.goofy.checkForNewMessages();

  env.setThreads([
    {
      href: "/messages/t/1",
      name: "Alice",
      unread: true,
      snippetNode: {
        childNodes: [
          {
            nodeType: 1,
            tagName: "SPAN",
            classList: { contains: (c) => c === "x1i1rx1s" },
            childNodes: [{ nodeType: 3, textContent: "Unread: " }],
          },
          { nodeType: 3, textContent: "You sent an attachment." },
        ],
      },
    },
    {
      href: "/messages/t/2",
      name: "Bob",
      snippet: "Hey You: check this",
      unread: true,
    },
  ]);
  env.goofy.checkForNewMessages();
  assert.deepEqual(notifications(env.messages), [
    {
      type: "notification",
      title: "Bob",
      body: "Hey You: check this",
      threadKey: "/messages/t/2",
    },
  ]);
});

test("updateBadgeCount emits 2 then 0 and suppresses repeated zeros", () => {
  const env = createFakeEnvironment({
    threads: [
      { href: "/messages/t/1", name: "Alice", snippet: "hi", unread: true },
      { href: "/messages/t/2", name: "Bob", snippet: "yo", unread: true },
    ],
  });
  env.goofy.updateBadgeCount();

  env.setThreads([
    { href: "/messages/t/1", name: "Alice", snippet: "hi", unread: false },
    { href: "/messages/t/2", name: "Bob", snippet: "yo", unread: false },
  ]);
  env.goofy.updateBadgeCount();
  env.goofy.updateBadgeCount();

  assert.deepEqual(badges(env.messages), [
    { type: "badge", count: 2 },
    { type: "badge", count: 0 },
  ]);
});

test("navigateToThread ignores non-string inputs and clicks absolute same-origin DOM link", () => {
  const absHref = "https://www.facebook.com/messages/t/abs1";
  const threads = [
    { href: absHref, name: "Abs", snippet: "hi", unread: false },
  ];
  const env = createFakeEnvironment({ threads });
  const initialHref = env.location.href;

  assert.doesNotThrow(() => {
    env.goofy.navigateToThread(123);
    env.goofy.navigateToThread({});
  });
  assert.equal(env.location.href, initialHref);

  env.goofy.navigateToThread(absHref);
  assert.equal(threads[0]._clicked(), true);
});

test("observe handles repeated removals and re-attachments with default null callbacks", () => {
  const env = createFakeEnvironment({
    threads: [{ href: "/messages/t/1", name: "Alice", snippet: "hi", unread: false }],
  });
  let calls = 0;
  const handle = env.goofy.observe('[role="navigation"] [role="grid"]', () => {
    calls += 1;
  });
  assert.equal(env.intervals.length, 0);

  for (let i = 0; i < 2; i += 1) {
    env.setGridPresent(false);
    env.triggerLifecycleChange();
    env.setGridPresent(true);
    env.flushTimeouts();
  }

  const activeContentObs = env.observers.filter(
    (o) => !o.disconnected && o.observed?.options?.subtree === true,
  );
  assert.equal(activeContentObs.length, 1);
  activeContentObs[0].fire();
  assert.equal(calls, 1);
  handle.disconnect();
  assert.equal(env.observers.every((o) => o.disconnected), true);
  assert.equal(env.resizeObservers.every((o) => o.disconnected), true);
});

test("reportHealth logs structural counts without private content on setup and firstRun", () => {
  const env = createFakeEnvironment({
    threads: [
      {
        href: "/messages/t/secret-thread-id",
        name: "Secret Person",
        snippet: "Private message body",
        unread: true,
        muted: false,
      },
      {
        href: "/messages/t/muted-secret",
        name: "Secret Group",
        snippet: "Muted secret text",
        unread: false,
        muted: true,
      },
    ],
  });

  const handle = env.goofy.init();
  const logs = env.messages
    .filter((m) => m.type === "log")
    .map((m) => m.message);
  const firstRunLog = logs.find((m) => m.includes("Health(firstRun):"));
  const setupLog = logs.find((m) => m.includes("Health(setup):"));

  assert.ok(firstRunLog, "expected Health(firstRun) log");
  assert.ok(setupLog, "expected Health(setup) log");
  assert.match(
    setupLog,
    /tablist=true inboxActive=true rows=2 hrefs=2 titles=2 snippets=2 unread=1 muted=1 bannerHidden=null newBtn=false search=false/,
  );

  for (const logLine of logs) {
    assert.equal(logLine.includes("Secret Person"), false);
    assert.equal(logLine.includes("Private message body"), false);
    assert.equal(logLine.includes("secret-thread-id"), false);
    assert.equal(logLine.includes("Secret Group"), false);
    assert.equal(logLine.includes("Muted secret text"), false);
  }

  handle.disconnect();
});

test("rows without div.xi81zsa fall back to second span.xlyipyv for snippet extraction", () => {
  const env = createFakeEnvironment({
    threads: [
      {
        href: "/messages/t/noxi",
        name: "Eve",
        snippet: "old fallback",
        unread: false,
        noXi81zsa: true,
      },
    ],
  });

  const handle = env.goofy.init();
  const logs = env.messages
    .filter((m) => m.type === "log")
    .map((m) => m.message);
  assert.match(logs.find((m) => m.includes("Health(setup):")), /rows=1 .*snippets=1/);

  env.setThreads([
    {
      href: "/messages/t/noxi",
      name: "Eve",
      snippet: "new fallback",
      unread: true,
      noXi81zsa: true,
    },
  ]);
  env.goofy.checkForNewMessages();
  assert.deepEqual(notifications(env.messages), [
    {
      type: "notification",
      title: "Eve",
      body: "new fallback",
      threadKey: "/messages/t/noxi",
    },
  ]);

  handle.disconnect();
});

test("E2EE snippet hydration from empty to text does not fire spurious notification, but follow-up does", () => {
  const env = createFakeEnvironment({
    threads: [
      {
        href: "/messages/t/e2ee",
        name: "Frank",
        snippet: "",
        unread: true,
      },
    ],
  });
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 0);

  // Decrypt finishes and fills in the old unread snippet -> must NOT notify
  env.setThreads([
    {
      href: "/messages/t/e2ee",
      name: "Frank",
      snippet: "Old decrypted msg",
      unread: true,
    },
  ]);
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 0);

  // Real follow-up message arrives -> MUST notify
  env.setThreads([
    {
      href: "/messages/t/e2ee",
      name: "Frank",
      snippet: "Brand new msg",
      unread: true,
    },
  ]);
  env.goofy.checkForNewMessages();
  assert.deepEqual(notifications(env.messages), [
    {
      type: "notification",
      title: "Frank",
      body: "Brand new msg",
      threadKey: "/messages/t/e2ee",
    },
  ]);
});

test("transient empty snippet flicker does not fire blank or duplicate notifications", () => {
  const env = createFakeEnvironment({
    threads: [
      {
        href: "/messages/t/flicker",
        name: "Grace",
        snippet: "Msg 1",
        unread: true,
      },
    ],
  });
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 0);

  // Transient re-render blanks snippet
  env.setThreads([
    {
      href: "/messages/t/flicker",
      name: "Grace",
      snippet: "",
      unread: true,
    },
  ]);
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 0);

  // Same snippet returns -> must NOT notify
  env.setThreads([
    {
      href: "/messages/t/flicker",
      name: "Grace",
      snippet: "Msg 1",
      unread: true,
    },
  ]);
  env.goofy.checkForNewMessages();
  assert.equal(notifications(env.messages).length, 0);
});

function themes(messages) {
  return messages.filter((m) => m.type === "theme");
}

test("isOpaqueCSSColor accepts opaque rgb/rgba/color-4 colors and rejects transparent or translucent values", () => {
  const env = createFakeEnvironment();
  assert.equal(env.goofy.isOpaqueCSSColor("rgb(28, 28, 29)"), true);
  assert.equal(env.goofy.isOpaqueCSSColor("rgba(255, 255, 255, 1)"), true);
  assert.equal(env.goofy.isOpaqueCSSColor("rgba(28, 28, 29, 0.995)"), true);
  assert.equal(env.goofy.isOpaqueCSSColor("rgb(28 28 29 / 100%)"), true);
  assert.equal(env.goofy.isOpaqueCSSColor("rgb(28 28 29)"), true);
  assert.equal(env.goofy.isOpaqueCSSColor("transparent"), false);
  assert.equal(env.goofy.isOpaqueCSSColor("rgba(0, 0, 0, 0)"), false);
  assert.equal(env.goofy.isOpaqueCSSColor("rgba(28, 28, 29, 0.4)"), false);
  assert.equal(env.goofy.isOpaqueCSSColor("rgb(28 28 29 / 50%)"), false);
  assert.equal(env.goofy.isOpaqueCSSColor("#1c1c1d"), false);
  assert.equal(env.goofy.isOpaqueCSSColor(""), false);
  assert.equal(env.goofy.isOpaqueCSSColor(null), false);
});

test("syncTheme walks up past transparent/translucent children, deduplicates, and updates on class/media changes", () => {
  const documentElement = { id: "html" };
  const body = { id: "body", parentElement: documentElement };
  const nav = { id: "nav", parentElement: body, querySelector: () => null };
  const header = { id: "header", parentElement: nav };

  const styles = new Map([
    [header, { backgroundColor: "transparent" }],
    [nav, { backgroundColor: "rgba(28, 28, 29, 0.4)" }],
    [body, { backgroundColor: "rgb(28, 28, 29)" }],
    [documentElement, { backgroundColor: "rgb(0, 0, 0)" }],
  ]);

  const env = createFakeEnvironment({
    documentElement,
    body,
    surfaceElements: {
      '[role="navigation"] header': header,
      '[role="navigation"]': nav,
      '[role="main"]': null,
    },
    computedStyles: styles,
    enableMatchMedia: true,
    prefersDark: true,
  });

  const handle = env.goofy.init();
  const themeObs = env.findThemeObserver();
  assert.ok(themeObs, "expected theme MutationObserver");
  assert.equal(themeObs.targets.length, 2);
  assert.equal(themeObs.targets[0].target, documentElement);
  assert.equal(themeObs.targets[1].target, body);
  assert.equal(env.getMediaListenerCount(), 1);
  assert.deepEqual(themes(env.messages), [
    { type: "theme", backgroundColor: "rgb(28, 28, 29)" },
  ]);

  // Repeated identical syncTheme is deduplicated
  env.goofy.syncTheme();
  assert.equal(themes(env.messages).length, 1);

  // Theme switches via documentElement class/style mutation
  styles.set(body, { backgroundColor: "rgb(255, 255, 255)" });
  themeObs.fire();
  assert.deepEqual(themes(env.messages), [
    { type: "theme", backgroundColor: "rgb(28, 28, 29)" },
    { type: "theme", backgroundColor: "rgb(255, 255, 255)" },
  ]);

  // Theme switches via matchMedia change event
  styles.set(body, { backgroundColor: "rgb(36, 37, 38)" });
  env.triggerMediaChange(true);
  assert.deepEqual(themes(env.messages), [
    { type: "theme", backgroundColor: "rgb(28, 28, 29)" },
    { type: "theme", backgroundColor: "rgb(255, 255, 255)" },
    { type: "theme", backgroundColor: "rgb(36, 37, 38)" },
  ]);

  // Disconnect cleans up both theme observer and matchMedia listener
  handle.disconnect();
  assert.equal(env.observers.every((o) => o.disconnected), true);
  assert.equal(env.getMediaListenerCount(), 0);
});

function makeHeaderNode(tagName, { parentElement = null, children = {} } = {}) {
  const attrs = new Map();
  return {
    tagName,
    parentElement,
    setAttribute(k, v) {
      attrs.set(k, v);
    },
    removeAttribute(k) {
      attrs.delete(k);
    },
    getAttribute(k) {
      return attrs.get(k) ?? null;
    },
    querySelector(sel) {
      return children[sel] ?? null;
    },
  };
}

test("markSidebarHeader prefers <header>, falls back cleanly without wrapping grid/search, and clears stale markers", () => {
  const marked = new Set();
  const track = (node) => {
    const origSet = node.setAttribute;
    const origRemove = node.removeAttribute;
    node.setAttribute = (k, v) => {
      origSet(k, v);
      if (k === "data-goofy-header" && v === "true") marked.add(node);
    };
    node.removeAttribute = (k) => {
      origRemove(k);
      if (k === "data-goofy-header") marked.delete(node);
    };
    return node;
  };

  const inboxHeader = track(makeHeaderNode("HEADER"));
  const subRowInner = track(makeHeaderNode("DIV"));
  const subHeaderRow = track(makeHeaderNode("DIV"));
  const navWithGrid = track(makeHeaderNode("DIV"));
  const heading = makeHeaderNode("H1", { parentElement: subRowInner });
  subRowInner.parentElement = subHeaderRow;
  subHeaderRow.parentElement = navWithGrid;

  let currentHeader = inboxHeader;
  let currentHeading = null;
  let hasGridInsideOuter = true;
  const nav = {
    querySelector(sel) {
      if (sel === "header") return currentHeader;
      if (sel === "h1") return currentHeading;
      return null;
    },
  };
  navWithGrid.parentElement = nav;
  navWithGrid.querySelector = (sel) =>
    hasGridInsideOuter && sel === '[role="grid"]' ? {} : null;

  const env = createFakeEnvironment({
    surfaceElements: { '[role="navigation"]': nav },
    markedHeaders: () => Array.from(marked),
  });

  // Explicit <header> wins
  env.goofy.markSidebarHeader();
  assert.equal(inboxHeader.getAttribute("data-goofy-header"), "true");
  assert.equal(subHeaderRow.getAttribute("data-goofy-header"), null);

  // Switch to sub-page without <header>: highest h1 ancestor not wrapping [role="grid"]
  currentHeader = null;
  currentHeading = heading;
  env.goofy.markSidebarHeader();
  assert.equal(inboxHeader.getAttribute("data-goofy-header"), null);
  assert.equal(subHeaderRow.getAttribute("data-goofy-header"), "true");
  assert.equal(subRowInner.getAttribute("data-goofy-header"), null);
  assert.equal(navWithGrid.getAttribute("data-goofy-header"), null);
});

test("init click listener refreshes markSidebarHeader on navigation clicks and cleans up on disconnect", () => {
  const marked = new Set();
  const track = (node) => {
    const origSet = node.setAttribute;
    const origRemove = node.removeAttribute;
    node.setAttribute = (k, v) => {
      origSet(k, v);
      if (k === "data-goofy-header" && v === "true") marked.add(node);
    };
    node.removeAttribute = (k) => {
      origRemove(k);
      if (k === "data-goofy-header") marked.delete(node);
    };
    return node;
  };

  let currentHeader = null;
  const nextHeader = track(makeHeaderNode("HEADER"));
  const nav = {
    querySelector(sel) {
      if (sel === "header") return currentHeader;
      return null;
    },
  };

  const env = createFakeEnvironment({
    surfaceElements: { '[role="navigation"]': nav },
    markedHeaders: () => Array.from(marked),
    enableEvents: true,
  });

  const handle = env.goofy.init();
  assert.equal(env.getDocListenerCount(), 5);
  assert.equal(nextHeader.getAttribute("data-goofy-header"), null);

  // Clicking outside navigation does not schedule re-mark
  currentHeader = nextHeader;
  env.dispatchDocClick({ closest: () => null });
  env.flushTimeouts();
  assert.equal(nextHeader.getAttribute("data-goofy-header"), null);

  // Clicking inside navigation schedules markSidebarHeader()
  env.dispatchDocClick({ closest: (sel) => (sel.includes('[role="navigation"]') ? nav : null) });
  env.flushTimeouts();
  assert.equal(nextHeader.getAttribute("data-goofy-header"), "true");

  // Pending click timer is cancelled and listener removed on disconnect
  nextHeader.removeAttribute("data-goofy-header");
  env.dispatchDocClick({ closest: (sel) => (sel.includes('[role="navigation"]') ? nav : null) });
  handle.disconnect();
  assert.equal(env.getDocListenerCount(), 0);
  env.flushTimeouts();
  assert.equal(nextHeader.getAttribute("data-goofy-header"), null);
});

test("markSidebarHeader skips navigation elements inside hidden [role=\"banner\"]", () => {
  const marked = new Set();
  const track = (node) => {
    const origSet = node.setAttribute;
    const origRemove = node.removeAttribute;
    node.setAttribute = (k, v) => {
      origSet(k, v);
      if (k === "data-goofy-header" && v === "true") marked.add(node);
    };
    node.removeAttribute = (k) => {
      origRemove(k);
      if (k === "data-goofy-header") marked.delete(node);
    };
    return node;
  };

  const bannerHeader = track(makeHeaderNode("HEADER"));
  bannerHeader.closest = (sel) => (sel === '[role="banner"]' ? {} : null);

  const bannerNav = {
    closest: (sel) => (sel === '[role="banner"]' ? {} : null),
    querySelector: (sel) => (sel === "header" ? bannerHeader : null),
  };

  const sidebarHeader = track(makeHeaderNode("HEADER"));
  const sidebarNav = {
    closest: (sel) => (sel === '[role="banner"]' ? null : sel === '[role="navigation"]' ? sidebarNav : null),
    querySelector: (sel) => (sel === "header" ? sidebarHeader : null),
  };
  const sidebarGrid = {
    closest: (sel) => (sel === '[role="banner"]' ? null : sel === '[role="navigation"]' ? sidebarNav : null),
  };

  const env = createFakeEnvironment({
    allElements: {
      '[role="navigation"]': [bannerNav, sidebarNav],
    },
    surfaceElements: {
      '[role="navigation"] header': bannerHeader,
      '[role="navigation"] [role="grid"]': sidebarGrid,
      '[role="navigation"] h1': null,
      '[role="navigation"]': bannerNav,
    },
    markedHeaders: () => Array.from(marked),
  });

  env.goofy.markSidebarHeader();
  assert.equal(bannerHeader.getAttribute("data-goofy-header"), null);
  assert.equal(sidebarHeader.getAttribute("data-goofy-header"), "true");
});

function makeDragElement({
  matchesInteractive = false,
  childNodes = [],
  parentElement = null,
  scrollHeight = 100,
  clientHeight = 100,
  scrollWidth = 100,
  clientWidth = 100,
  rect = { left: 0, top: 0, right: 200, bottom: 100 },
} = {}) {
  return {
    nodeType: 1,
    childNodes,
    parentElement,
    scrollHeight,
    clientHeight,
    scrollWidth,
    clientWidth,
    closest(sel) {
      if (matchesInteractive && sel.includes("button")) return this;
      return null;
    },
    getBoundingClientRect() {
      return rect;
    },
  };
}

test("isDraggableDeadSpace allows dead space and user-select:none text while rejecting interactive, selectable, modified, and scrollbar targets", () => {
  const emptyDiv = makeDragElement();
  const nonSelectableTitle = makeDragElement({
    childNodes: [{ nodeType: 3, textContent: "Chats" }],
  });
  const selectableText = makeDragElement({
    childNodes: [{ nodeType: 3, textContent: "Hello world" }],
  });
  const buttonEl = makeDragElement({ matchesInteractive: true });
  const pointerDiv = makeDragElement();
  const textCursorDiv = makeDragElement();
  const grabDiv = makeDragElement();
  const scrollableDiv = makeDragElement({
    scrollHeight: 400,
    clientHeight: 100,
    scrollWidth: 200,
    clientWidth: 200,
    rect: { left: 0, top: 0, right: 200, bottom: 100 },
  });
  const childOfScrollable = makeDragElement({ parentElement: scrollableDiv });

  const styles = new Map([
    [emptyDiv, { cursor: "default", userSelect: "auto" }],
    [nonSelectableTitle, { cursor: "default", userSelect: "none" }],
    [selectableText, { cursor: "default", userSelect: "text" }],
    [buttonEl, { cursor: "default", userSelect: "none" }],
    [pointerDiv, { cursor: "pointer", userSelect: "none" }],
    [textCursorDiv, { cursor: "text", userSelect: "none" }],
    [grabDiv, { cursor: "grab", userSelect: "none" }],
    [scrollableDiv, { cursor: "default", userSelect: "none", overflowY: "auto" }],
    [childOfScrollable, { cursor: "default", userSelect: "none" }],
  ]);

  const env = createFakeEnvironment({ computedStyles: styles });
  const baseEvent = (overrides = {}) => ({
    button: 0,
    metaKey: false,
    ctrlKey: false,
    altKey: false,
    shiftKey: false,
    defaultPrevented: false,
    target: emptyDiv,
    clientX: 50,
    clientY: 20,
    ...overrides,
  });

  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ target: emptyDiv })), true);
  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ target: nonSelectableTitle })), true);
  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ target: selectableText })), false);
  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ target: buttonEl })), false);
  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ target: pointerDiv })), false);
  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ target: textCursorDiv })), false);
  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ target: grabDiv })), false);
  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ button: 2 })), false);
  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ metaKey: true })), false);
  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ shiftKey: true })), false);
  assert.equal(env.goofy.isDraggableDeadSpace(baseEvent({ defaultPrevented: true })), false);
  // Near vertical scrollbar track of scrollable ancestor (right edge = 200, within 14px)
  assert.equal(
    env.goofy.isDraggableDeadSpace(baseEvent({ target: childOfScrollable, clientX: 192, clientY: 50 })),
    false,
  );
  // Well clear of scrollbar track
  assert.equal(
    env.goofy.isDraggableDeadSpace(baseEvent({ target: childOfScrollable, clientX: 100, clientY: 50 })),
    true,
  );
});

test("setupWindowDrag triggers drag after 4px threshold, clears selection, handles dblclick zoom, and cleans up", () => {
  const deadSpace = makeDragElement();
  const buttonEl = makeDragElement({ matchesInteractive: true });
  const styles = new Map([
    [deadSpace, { cursor: "default", userSelect: "none" }],
    [buttonEl, { cursor: "pointer", userSelect: "none" }],
  ]);

  const env = createFakeEnvironment({
    computedStyles: styles,
    enableEvents: true,
    enableWindowEvents: true,
  });

  const handle = env.goofy.setupWindowDrag();
  assert.equal(env.getDocListenerCount(), 2);
  assert.equal(env.getWindowListenerCount(), 0);

  const drags = () => env.messages.filter((m) => m.type === "startWindowDrag");
  const zooms = () => env.messages.filter((m) => m.type === "toggleWindowZoom");

  // Small move (< 4px) attaches drag listeners while dragging, does not trigger drag
  env.dispatchDocEvent("mousedown", { button: 0, target: deadSpace, clientX: 100, clientY: 20 });
  assert.equal(env.getDocListenerCount(), 4);
  assert.equal(env.getWindowListenerCount(), 1);
  env.dispatchDocEvent("mousemove", { buttons: 1, clientX: 102, clientY: 22 });
  assert.equal(drags().length, 0);

  // Move >= 4px triggers drag once, clears selection, and detaches drag listeners
  env.dispatchDocEvent("mousemove", { buttons: 1, clientX: 106, clientY: 20 });
  assert.equal(env.getDocListenerCount(), 2);
  assert.equal(env.getWindowListenerCount(), 0);
  env.dispatchDocEvent("mousemove", { buttons: 1, clientX: 120, clientY: 20 });
  assert.equal(drags().length, 1);
  assert.equal(env.getSelectionClearedCount(), 1);

  // mouseup cancels pending drag and detaches drag listeners
  env.dispatchDocEvent("mousedown", { button: 0, target: deadSpace, clientX: 100, clientY: 20 });
  assert.equal(env.getDocListenerCount(), 4);
  env.dispatchDocEvent("mouseup", {});
  assert.equal(env.getDocListenerCount(), 2);
  assert.equal(env.getWindowListenerCount(), 0);
  env.dispatchDocEvent("mousemove", { buttons: 1, clientX: 140, clientY: 20 });
  assert.equal(drags().length, 1);

  // mousedown on interactive button never attaches drag listeners
  env.dispatchDocEvent("mousedown", { button: 0, target: buttonEl, clientX: 10, clientY: 10 });
  assert.equal(env.getDocListenerCount(), 2);
  assert.equal(env.getWindowListenerCount(), 0);

  // dblclick in top 56px dead space toggles zoom; lower or on button does not
  env.dispatchDocEvent("dblclick", { button: 0, target: deadSpace, clientX: 100, clientY: 24 });
  assert.equal(zooms().length, 1);
  env.dispatchDocEvent("dblclick", { button: 0, target: deadSpace, clientX: 100, clientY: 120 });
  env.dispatchDocEvent("dblclick", { button: 0, target: buttonEl, clientX: 100, clientY: 24 });
  assert.equal(zooms().length, 1);

  // disconnect removes all listeners
  handle.disconnect();
  assert.equal(env.getDocListenerCount(), 0);
  assert.equal(env.getWindowListenerCount(), 0);
});

test("markSidebarHeader stops before [role=\"tablist\"] and refreshes on popstate", () => {
  const marked = new Set();
  const track = (node) => {
    const origSet = node.setAttribute;
    const origRemove = node.removeAttribute;
    node.setAttribute = (k, v) => {
      origSet(k, v);
      if (k === "data-goofy-header" && v === "true") marked.add(node);
    };
    node.removeAttribute = (k) => {
      origRemove(k);
      if (k === "data-goofy-header") marked.delete(node);
    };
    return node;
  };

  const navWithTablist = track(makeHeaderNode("DIV"));
  navWithTablist.querySelector = (sel) => (sel === '[role="tablist"]' ? {} : null);
  const headerRow = track(makeHeaderNode("DIV", { parentElement: navWithTablist }));
  const heading = makeHeaderNode("H1", { parentElement: headerRow });

  let currentHeading = null;
  const nav = {
    querySelector(sel) {
      if (sel === "header") return null;
      if (sel === "h1") return currentHeading;
      return null;
    },
  };
  navWithTablist.parentElement = nav;

  const env = createFakeEnvironment({
    surfaceElements: { '[role="navigation"]': nav },
    markedHeaders: () => Array.from(marked),
    enableEvents: true,
    enableWindowEvents: true,
  });

  const handle = env.goofy.init();
  assert.equal(headerRow.getAttribute("data-goofy-header"), null);

  currentHeading = heading;
  env.dispatchWindowEvent("popstate");
  assert.equal(headerRow.getAttribute("data-goofy-header"), "true");
  assert.equal(navWithTablist.getAttribute("data-goofy-header"), null);

  handle.disconnect();
  assert.equal(env.getDocListenerCount(), 0);
  assert.equal(env.getWindowListenerCount(), 0);
});

test("markSidebarHeader ignores hidden Comet-cached headers and marks visible Chats div after Marketplace back", () => {
  const marked = new Set();
  const track = (node) => {
    const origSet = node.setAttribute;
    const origRemove = node.removeAttribute;
    node.setAttribute = (k, v) => {
      origSet(k, v);
      if (k === "data-goofy-header" && v === "true") marked.add(node);
    };
    node.removeAttribute = (k) => {
      origRemove(k);
      if (k === "data-goofy-header") marked.delete(node);
    };
    return node;
  };

  let mpVisible = false;
  let inboxVisible = true;
  const hiddenRect = { left: 0, top: 0, width: 0, height: 0 };
  const navRect = { left: 0, top: 0, width: 360, height: 700 };
  const headerRect = { left: 0, top: 0, width: 360, height: 49 };
  const h1Rect = { left: 16, top: 14, width: 120, height: 28 };

  const mpHeader = track(makeHeaderNode("HEADER"));
  mpHeader.getBoundingClientRect = () => (mpVisible ? headerRect : hiddenRect);
  const mpNav = {
    getBoundingClientRect: () => (mpVisible ? navRect : hiddenRect),
    querySelectorAll: (sel) => (sel === "header" ? [mpHeader] : []),
  };

  const chatsHeader = track(makeHeaderNode("DIV"));
  chatsHeader.getBoundingClientRect = () => (inboxVisible ? headerRect : hiddenRect);
  const chatsH1 = {
    parentElement: chatsHeader,
    getBoundingClientRect: () => (inboxVisible ? h1Rect : hiddenRect),
  };
  const inboxNav = {
    getBoundingClientRect: () => (inboxVisible ? navRect : hiddenRect),
    querySelectorAll: (sel) => {
      if (sel === "header") return [];
      if (sel === 'h1, h2, [role="heading"]') return [chatsH1];
      return [];
    },
  };
  chatsHeader.parentElement = inboxNav;

  const env = createFakeEnvironment({
    allElements: { '[role="navigation"]': [mpNav, inboxNav] },
    markedHeaders: () => Array.from(marked),
  });

  // Marketplace cached hidden ahead of Inbox -> Inbox Chats div is marked
  env.goofy.markSidebarHeader();
  assert.equal(mpHeader.getAttribute("data-goofy-header"), null);
  assert.equal(chatsHeader.getAttribute("data-goofy-header"), "true");

  // Navigate to Marketplace -> Marketplace header is marked, Chats unmarked
  mpVisible = true;
  inboxVisible = false;
  env.goofy.markSidebarHeader();
  assert.equal(mpHeader.getAttribute("data-goofy-header"), "true");
  assert.equal(chatsHeader.getAttribute("data-goofy-header"), null);

  // Back to Inbox (Marketplace stays hidden in DOM) -> Chats header re-marked
  mpVisible = false;
  inboxVisible = true;
  env.goofy.markSidebarHeader();
  assert.equal(mpHeader.getAttribute("data-goofy-header"), null);
  assert.equal(chatsHeader.getAttribute("data-goofy-header"), "true");
});

test("observeSidebarHeader self-heals on location change and when marked header becomes hidden", () => {
  const marked = new Set();
  const track = (node) => {
    const origSet = node.setAttribute;
    const origRemove = node.removeAttribute;
    node.setAttribute = (k, v) => {
      origSet(k, v);
      if (k === "data-goofy-header" && v === "true") marked.add(node);
    };
    node.removeAttribute = (k) => {
      origRemove(k);
      if (k === "data-goofy-header") marked.delete(node);
    };
    return node;
  };

  let visibleA = true;
  const headerA = track(makeHeaderNode("HEADER"));
  headerA.getBoundingClientRect = () =>
    visibleA ? { left: 0, top: 0, width: 360, height: 49 } : { left: 0, top: 0, width: 0, height: 0 };
  const headerB = track(makeHeaderNode("HEADER"));
  headerB.getBoundingClientRect = () =>
    !visibleA ? { left: 0, top: 0, width: 360, height: 49 } : { left: 0, top: 0, width: 0, height: 0 };
  const nav = {
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 360, height: 700 }),
    querySelectorAll: (sel) => (sel === "header" ? [headerA, headerB] : []),
  };

  const env = createFakeEnvironment({
    allElements: { '[role="navigation"]': [nav] },
    markedHeaders: () => Array.from(marked),
  });
  const handle = env.goofy.observeSidebarHeader();
  assert.equal(env.intervals.length, 0);
  assert.equal(headerA.getAttribute("data-goofy-header"), "true");
  assert.equal(headerB.getAttribute("data-goofy-header"), null);

  // Swap visibility without click/popstate; lifecycle ResizeObserver/MutationObserver self-heals
  visibleA = false;
  env.triggerLifecycleChange(headerA);
  env.flushTimeouts();
  assert.equal(headerA.getAttribute("data-goofy-header"), null);
  assert.equal(headerB.getAttribute("data-goofy-header"), "true");

  handle.disconnect();
  assert.equal(env.observers.every((o) => o.disconnected), true);
  assert.equal(env.resizeObservers.every((o) => o.disconnected), true);
  assert.equal(env.intervals.length, 0);
});

test("observe uses stepped retry backoff by default and re-attaches when grid becomes hidden", () => {
  const hiddenGrid = { id: "grid-hidden" };
  const visibleGrid = { id: "grid-visible" };
  const styles = new Map([
    [hiddenGrid, { display: "none" }],
    [visibleGrid, { display: "block" }],
  ]);

  let currentGrids = [];
  const env = createFakeEnvironment({
    allElements: {
      get '[role="navigation"] [role="grid"]'() {
        return currentGrids;
      },
    },
    computedStyles: styles,
  });

  const handle = env.goofy.observe('[role="navigation"] [role="grid"]', () => {});
  assert.equal(env.timeouts.at(-1).ms, 250);
  env.flushTimeouts();
  assert.equal(env.timeouts.at(-1).ms, 500);
  env.flushTimeouts();
  assert.equal(env.timeouts.at(-1).ms, 1000);
  env.flushTimeouts();
  assert.equal(env.timeouts.at(-1).ms, 3000);

  // Mount visible grid -> attaches (mountObserver disconnected, contentObserver + lifecycle watchers active)
  currentGrids = [hiddenGrid, visibleGrid];
  env.flushTimeouts();
  assert.equal(env.intervals.length, 0);
  assert.equal(env.observers[0].disconnected, true);
  const contentObs = env.observers[1];
  assert.equal(contentObs.disconnected, false);

  // Hide the attached grid (still in DOM) -> lifecycle watcher detaches and re-attaches
  styles.set(visibleGrid, { display: "none" });
  currentGrids = [visibleGrid];
  env.triggerLifecycleChange(visibleGrid);
  assert.equal(contentObs.disconnected, true);

  handle.disconnect();
});

test("isDraggableDeadSpace rejects svg, focusable tabindex, and multi-line [dir=\"auto\"] containers", () => {
  const makeTarget = ({ matchSelector = null, textContainer = null } = {}) => ({
    nodeType: 1,
    childNodes: [],
    parentElement: null,
    closest(sel) {
      if (matchSelector && sel.includes(matchSelector)) return this;
      if (sel === '[dir="auto"]') return textContainer;
      return null;
    },
  });

  const svgEl = makeTarget({ matchSelector: "svg" });
  const focusableEl = makeTarget({ matchSelector: '[tabindex]:not([tabindex="-1"])' });
  const multiLineWrapper = makeTarget({
    textContainer: { textContent: "Line 1\nLine 2" },
  });
  const nonSelectableHeader = makeTarget({
    textContainer: { textContent: "Chats" },
  });

  const styles = new Map([
    [svgEl, { cursor: "default", userSelect: "none" }],
    [focusableEl, { cursor: "default", userSelect: "none" }],
    [multiLineWrapper, { cursor: "default", userSelect: "auto" }],
    [nonSelectableHeader, { cursor: "default", userSelect: "none" }],
  ]);

  const env = createFakeEnvironment({
    computedStyles: (el) => {
      if (styles.has(el)) return styles.get(el);
      if (el?.textContent === "Line 1\nLine 2") return { userSelect: "text" };
      if (el?.textContent === "Chats") return { userSelect: "none" };
      return { cursor: "default", userSelect: "auto" };
    },
  });

  const ev = (target) => ({
    button: 0,
    metaKey: false,
    ctrlKey: false,
    altKey: false,
    shiftKey: false,
    defaultPrevented: false,
    target,
    clientX: 50,
    clientY: 20,
  });

  assert.equal(env.goofy.isDraggableDeadSpace(ev(svgEl)), false);
  assert.equal(env.goofy.isDraggableDeadSpace(ev(focusableEl)), false);
  assert.equal(env.goofy.isDraggableDeadSpace(ev(multiLineWrapper)), false);
  assert.equal(env.goofy.isDraggableDeadSpace(ev(nonSelectableHeader)), true);
});

test("checkForNewMessages and updateBadgeCount scope to provided visible grid and skip duplicate dot scan", () => {
  const rowAnchor = {
    getAttribute: (k) => (k === "href" ? "/messages/t/visible" : null),
    querySelector: (sel) => {
      if (sel === "span.xlyipyv") return { textContent: "Alice" };
      if (sel === "div.xi81zsa span") return { childNodes: [{ nodeType: 3, textContent: "hi" }] };
      if (sel === '[role="button"] .x1spa7qu') return {};
      return null;
    },
    querySelectorAll: () => [],
  };

  let gridDotQueries = 0;
  const visibleGrid = {
    querySelectorAll(sel) {
      if (sel === '[role="row"] a') return [rowAnchor];
      if (sel === '[role="row"] [role="button"] .x1spa7qu') {
        gridDotQueries += 1;
        return [{}];
      }
      return [];
    },
  };

  // Document contains 99 fake hidden unread threads; scoped call must ignore them
  const env = createFakeEnvironment({
    threads: Array.from({ length: 5 }, (_, i) => ({
      href: `/messages/t/hidden${i}`,
      name: `Hidden${i}`,
      snippet: "hidden",
      unread: true,
    })),
  });

  const unreadCount = env.goofy.checkForNewMessages(visibleGrid);
  assert.equal(unreadCount, 1);
  env.goofy.updateBadgeCount(visibleGrid, unreadCount);
  assert.equal(gridDotQueries, 0);
  assert.deepEqual(badges(env.messages), [{ type: "badge", count: 1 }]);
});

function createTrackedNode(tagName, { parentElement = null, children = {} } = {}) {
  const attrs = new Map();
  const node = {
    nodeType: 1,
    tagName,
    parentElement,
    setAttribute(k, v) {
      attrs.set(k, v);
      node._onAttrChange?.(k, v, true);
    },
    removeAttribute(k) {
      attrs.delete(k);
      node._onAttrChange?.(k, null, false);
    },
    getAttribute(k) {
      return attrs.get(k) ?? null;
    },
    querySelector(sel) {
      return children[sel] ?? null;
    },
  };
  return node;
}

function createMarkerTrackers() {
  const headers = new Set();
  const lightboxControls = new Set();
  const track = (node) => {
    node._onAttrChange = (k, v, isSet) => {
      if (k === "data-goofy-header") {
        if (isSet && v === "true") headers.add(node);
        else headers.delete(node);
      }
      if (k === "data-goofy-lightbox-control") {
        if (isSet && v === "true") lightboxControls.add(node);
        else lightboxControls.delete(node);
      }
    };
    return node;
  };
  return {
    track,
    markedHeaders: () => Array.from(headers),
    markedLightboxControls: () => Array.from(lightboxControls),
  };
}

test("markSidebarHeader promotes common bounded row for sibling Back button, skips grid controls, and stays stable after CSS shift", () => {
  const trackers = createMarkerTrackers();
  const navRect = { left: 0, top: 0, width: 360, height: 700 };
  const rowRect = { left: 0, top: 0, width: 360, height: 52 };

  const commonRow = trackers.track(createTrackedNode("DIV"));
  const header = trackers.track(createTrackedNode("HEADER", { parentElement: commonRow }));
  const backWrap = createTrackedNode("DIV", { parentElement: commonRow });
  const backBtn = trackers.track(createTrackedNode("BUTTON", { parentElement: backWrap }));
  const gridRowLink = trackers.track(createTrackedNode("A"));
  gridRowLink.closest = (sel) => (sel.includes('[role="grid"]') ? {} : null);

  let cssShifted = false;
  commonRow.getBoundingClientRect = () => rowRect;
  commonRow.contains = (node) =>
    node === commonRow || node === header || node === backWrap || node === backBtn;
  header.getBoundingClientRect = () => ({ left: cssShifted ? 76 : 38, top: 4, width: 200, height: 40 });
  backBtn.getBoundingClientRect = () => ({ left: cssShifted ? 46 : 8, top: 10, width: 32, height: 32 });
  gridRowLink.getBoundingClientRect = () => ({ left: 8, top: 16, width: 200, height: 40 });

  const nav = {
    getBoundingClientRect: () => navRect,
    querySelectorAll(sel) {
      if (sel === "header") return [header];
      if (sel === '[role="button"], button, a') return [backBtn, gridRowLink];
      return [];
    },
  };
  commonRow.parentElement = nav;

  const env = createFakeEnvironment({
    allElements: { '[role="navigation"]': [nav] },
    markedHeaders: trackers.markedHeaders,
    markedLightboxControls: trackers.markedLightboxControls,
    computedStyles: (el) => {
      if (el === commonRow && cssShifted) return { paddingLeft: "38px", position: "static" };
      return { paddingLeft: "0px", marginLeft: "0px", position: "static" };
    },
  });

  // First run promotes marker from <header> to common row wrapping Back button
  env.goofy.markSidebarHeader();
  assert.equal(commonRow.getAttribute("data-goofy-header"), "true");
  assert.equal(header.getAttribute("data-goofy-header"), null);
  assert.equal(gridRowLink.getAttribute("data-goofy-header"), null);

  // Simulate CSS padding-left: 38px shifting Back button right; second run must remain stable
  cssShifted = true;
  env.goofy.markSidebarHeader();
  assert.equal(commonRow.getAttribute("data-goofy-header"), "true");
  assert.equal(header.getAttribute("data-goofy-header"), null);

  // When common ancestor contains a visible [role="grid"] or exceeds height 90, mark both rows separately
  const separateTrackers = createMarkerTrackers();
  const tallContainer = separateTrackers.track(createTrackedNode("DIV"));
  const headingRow = separateTrackers.track(createTrackedNode("DIV", { parentElement: tallContainer }));
  const backRow = separateTrackers.track(createTrackedNode("DIV", { parentElement: tallContainer }));
  const separateBack = separateTrackers.track(createTrackedNode("BUTTON", { parentElement: backRow }));
  const separateHeading = createTrackedNode("H1", { parentElement: headingRow });
  const fakeGrid = { getBoundingClientRect: () => ({ left: 0, top: 100, width: 360, height: 400 }) };

  tallContainer.getBoundingClientRect = () => ({ left: 0, top: 0, width: 360, height: 600 });
  tallContainer.querySelectorAll = (sel) => (sel === '[role="grid"]' ? [fakeGrid] : []);
  tallContainer.contains = (node) =>
    node === tallContainer ||
    node === headingRow ||
    node === backRow ||
    node === separateBack ||
    node === separateHeading;
  headingRow.getBoundingClientRect = () => ({ left: 0, top: 0, width: 360, height: 44 });
  headingRow.contains = (node) => node === headingRow || node === separateHeading;
  backRow.getBoundingClientRect = () => ({ left: 0, top: 0, width: 36, height: 44 });
  backRow.contains = (node) => node === backRow || node === separateBack;
  separateBack.getBoundingClientRect = () => ({ left: 6, top: 10, width: 28, height: 28 });
  separateHeading.getBoundingClientRect = () => ({ left: 48, top: 12, width: 120, height: 28 });

  const sepNav = {
    getBoundingClientRect: () => navRect,
    querySelectorAll(sel) {
      if (sel === "header") return [];
      if (sel === 'h1, h2, [role="heading"]') return [separateHeading];
      if (sel === '[role="button"], button, a') return [separateBack];
      return [];
    },
  };
  tallContainer.parentElement = sepNav;

  const sepEnv = createFakeEnvironment({
    allElements: { '[role="navigation"]': [sepNav] },
    markedHeaders: separateTrackers.markedHeaders,
    markedLightboxControls: separateTrackers.markedLightboxControls,
  });

  sepEnv.goofy.markSidebarHeader();
  assert.equal(headingRow.getAttribute("data-goofy-header"), "true");
  assert.equal(backRow.getAttribute("data-goofy-header"), "true");
  assert.equal(tallContainer.getAttribute("data-goofy-header"), null);
});

test("markSidebarHeader falls back to narrow [role=\"main\"] top bar and unmarks when sidebar returns", () => {
  const trackers = createMarkerTrackers();
  let navVisible = false;
  let useDivBar = true;
  let mainBackLeft = 8;

  const navHeader = trackers.track(createTrackedNode("HEADER"));
  navHeader.getBoundingClientRect = () =>
    navVisible ? { left: 0, top: 0, width: 320, height: 48 } : { left: 0, top: 0, width: 0, height: 0 };
  const nav = {
    getBoundingClientRect: () =>
      navVisible ? { left: 0, top: 0, width: 320, height: 700 } : { left: 0, top: 0, width: 0, height: 0 },
    querySelectorAll: (sel) => (sel === "header" ? [navHeader] : []),
  };

  const mainHeader = trackers.track(createTrackedNode("HEADER"));
  mainHeader.getBoundingClientRect = () => ({ left: 0, top: 0, width: 480, height: 50 });
  const mainDivBar = trackers.track(createTrackedNode("DIV"));
  mainDivBar.getBoundingClientRect = () =>
    useDivBar ? { left: 0, top: 0, width: 480, height: 48 } : { left: 0, top: 0, width: 0, height: 0 };
  const mainBackBtn = trackers.track(createTrackedNode("BUTTON"));
  mainBackBtn.getBoundingClientRect = () => ({ left: mainBackLeft, top: 10, width: 32, height: 32 });

  const main = {
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 480, height: 700 }),
    querySelectorAll(sel) {
      if (sel === "header") return useDivBar ? [] : [mainHeader];
      if (sel === "div") return useDivBar ? [mainDivBar] : [];
      if (sel === '[role="button"], button, a') return [mainBackBtn];
      return [];
    },
  };

  const env = createFakeEnvironment({
    allElements: {
      '[role="navigation"]': [nav],
      '[role="main"]': [main],
    },
    markedHeaders: trackers.markedHeaders,
    markedLightboxControls: trackers.markedLightboxControls,
    contains: (el) => el === navHeader || el === mainHeader || el === mainDivBar || el === mainBackBtn,
  });

  // Narrow mode with div top bar
  const handle = env.goofy.observeSidebarHeader();
  assert.equal(mainDivBar.getAttribute("data-goofy-header"), "true");
  assert.equal(navHeader.getAttribute("data-goofy-header"), null);

  // Switch to <header> top bar inside narrow [role="main"]
  useDivBar = false;
  mainBackLeft = 8;
  env.triggerStructuralMutation([{ target: main, addedNodes: [mainHeader], removedNodes: [mainDivBar] }]);
  env.flushTimeouts();
  assert.equal(mainDivBar.getAttribute("data-goofy-header"), null);
  assert.equal(mainHeader.getAttribute("data-goofy-header"), "true");

  // Unmark [role="main"] automatically when sidebar [role="navigation"] reappears
  navVisible = true;
  env.triggerLifecycleChange(nav);
  env.flushTimeouts();
  assert.equal(navHeader.getAttribute("data-goofy-header"), "true");
  assert.equal(mainHeader.getAttribute("data-goofy-header"), null);

  handle.disconnect();
});

test("markSidebarHeader clears [role=\"dialog\"] lightbox controls (top-bar and standalone) and cleans up on close", () => {
  const trackers = createMarkerTrackers();
  let dialogOpen = true;
  let useTopBar = true;
  let standaloneShifted = false;

  const dialog = {
    getBoundingClientRect: () =>
      dialogOpen ? { left: 0, top: 0, width: 900, height: 700 } : { left: 0, top: 0, width: 0, height: 0 },
  };
  const smallDialog = {
    getBoundingClientRect: () => ({ left: 200, top: 150, width: 150, height: 150 }),
    querySelectorAll: () => [smallDialogBtn],
  };
  const smallDialogBtn = trackers.track(createTrackedNode("BUTTON"));
  smallDialogBtn.getBoundingClientRect = () => ({ left: 10, top: 10, width: 32, height: 32 });

  const topBar = trackers.track(createTrackedNode("DIV", { parentElement: dialog }));
  topBar.getBoundingClientRect = () => ({ left: 0, top: 0, width: 900, height: 52 });
  const topBarClose = trackers.track(createTrackedNode("BUTTON", { parentElement: topBar }));
  topBarClose.getBoundingClientRect = () => ({ left: 12, top: 10, width: 32, height: 32 });

  const standaloneClose = trackers.track(createTrackedNode("BUTTON", { parentElement: dialog }));
  standaloneClose.getBoundingClientRect = () => ({
    left: standaloneShifted ? 38 : 0,
    top: 12,
    width: 36,
    height: 36,
  });

  dialog.querySelectorAll = (sel) => {
    if (sel === '[role="button"], button, a') {
      return useTopBar ? [topBarClose] : [standaloneClose];
    }
    return [];
  };

  const env = createFakeEnvironment({
    allElements: {
      '[role="navigation"]': [],
      '[role="main"]': [],
      '[role="dialog"]': [smallDialog, dialog],
    },
    markedHeaders: trackers.markedHeaders,
    markedLightboxControls: trackers.markedLightboxControls,
    contains: () => dialogOpen,
    computedStyles: (el) => {
      if (el === standaloneClose) {
        return {
          position: "fixed",
          marginLeft: standaloneShifted ? "38px" : "0px",
          paddingLeft: "0px",
        };
      }
      return { position: "static", marginLeft: "0px", paddingLeft: "0px" };
    },
  });

  // Top-bar dialog marks container with data-goofy-header and ignores small non-top-left dialog
  const handle = env.goofy.observeSidebarHeader();
  assert.equal(topBar.getAttribute("data-goofy-header"), "true");
  assert.equal(topBarClose.getAttribute("data-goofy-lightbox-control"), null);
  assert.equal(smallDialogBtn.getAttribute("data-goofy-lightbox-control"), null);

  // Standalone fixed close button gets data-goofy-lightbox-control and clears topBar header
  useTopBar = false;
  env.triggerStructuralMutation([{ target: dialog, addedNodes: [standaloneClose], removedNodes: [topBar] }]);
  env.flushTimeouts();
  assert.equal(topBar.getAttribute("data-goofy-header"), null);
  assert.equal(standaloneClose.getAttribute("data-goofy-lightbox-control"), "true");

  // Idempotent after CSS applies margin-left: 38px
  standaloneShifted = true;
  env.goofy.markSidebarHeader();
  assert.equal(standaloneClose.getAttribute("data-goofy-lightbox-control"), "true");

  // Closing the dialog removes stale data-goofy-lightbox-control marker
  dialogOpen = false;
  env.triggerStructuralMutation([{ target: dialog, addedNodes: [], removedNodes: [standaloneClose] }]);
  env.flushTimeouts();
  assert.equal(standaloneClose.getAttribute("data-goofy-lightbox-control"), null);
  assert.equal(topBar.getAttribute("data-goofy-header"), null);

  handle.disconnect();
});

test("observeSidebarHeader registers debounced resize listener and cleans up on disconnect", () => {
  const trackers = createMarkerTrackers();
  let navVisible = true;

  const navHeader = trackers.track(createTrackedNode("HEADER"));
  navHeader.getBoundingClientRect = () =>
    navVisible ? { left: 0, top: 0, width: 320, height: 48 } : { left: 0, top: 0, width: 0, height: 0 };
  const nav = {
    getBoundingClientRect: () =>
      navVisible ? { left: 0, top: 0, width: 320, height: 700 } : { left: 0, top: 0, width: 0, height: 0 },
    querySelectorAll: (sel) => (sel === "header" ? [navHeader] : []),
  };

  const mainHeader = trackers.track(createTrackedNode("HEADER"));
  mainHeader.getBoundingClientRect = () => ({ left: 0, top: 0, width: 480, height: 48 });
  const main = {
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 480, height: 700 }),
    querySelectorAll: (sel) => (sel === "header" ? [mainHeader] : []),
  };

  const env = createFakeEnvironment({
    allElements: {
      '[role="navigation"]': [nav],
      '[role="main"]': [main],
    },
    markedHeaders: trackers.markedHeaders,
    markedLightboxControls: trackers.markedLightboxControls,
    enableWindowEvents: true,
    contains: (el) => el === navHeader || el === mainHeader,
  });

  const handle = env.goofy.observeSidebarHeader();
  assert.equal(env.getWindowListenerCount(), 3);
  assert.equal(navHeader.getAttribute("data-goofy-header"), "true");

  // Rapid resize events debounce refresh until timeout flushes
  navVisible = false;
  env.dispatchWindowEvent("resize");
  env.dispatchWindowEvent("resize");
  assert.equal(navHeader.getAttribute("data-goofy-header"), "true");
  assert.equal(mainHeader.getAttribute("data-goofy-header"), null);

  env.flushTimeouts();
  assert.equal(navHeader.getAttribute("data-goofy-header"), null);
  assert.equal(mainHeader.getAttribute("data-goofy-header"), "true");

  // Disconnect cancels pending resize timer and removes all window listeners
  navVisible = true;
  env.dispatchWindowEvent("resize");
  handle.disconnect();
  assert.equal(env.getWindowListenerCount(), 0);
  env.flushTimeouts();
  assert.equal(mainHeader.getAttribute("data-goofy-header"), "true");
});

test("hasUnsentDraft detects non-whitespace text in visible composers only", () => {
  const selector =
    '[role="main"] [role="textbox"][contenteditable="true"], [role="main"] textarea';

  let composers = [];
  const styles = new Map();
  const env = createFakeEnvironment({
    allElements: {
      get [selector]() {
        return composers;
      },
    },
    computedStyles: styles,
  });

  const makeComposer = ({
    tagName = "DIV",
    textContent = "",
    value = "",
    rect = { width: 200, height: 24 },
    style = { display: "block", visibility: "visible" },
    hiddenAncestor = false,
  } = {}) => {
    const el = {
      tagName,
      textContent,
      value,
      closest: (sel) => (hiddenAncestor && sel === "[hidden]" ? {} : null),
      getBoundingClientRect: () => rect,
    };
    styles.set(el, style);
    return el;
  };

  // No composer present
  assert.equal(env.goofy.hasUnsentDraft(), false);

  // Empty Lexical paragraph (<p><br></p> has empty textContent) and whitespace-only content
  composers = [makeComposer({ textContent: "" }), makeComposer({ textContent: "  \n\t " })];
  assert.equal(env.goofy.hasUnsentDraft(), false);

  // Visible contenteditable with typed text
  composers = [makeComposer({ textContent: "Hello" })];
  assert.equal(env.goofy.hasUnsentDraft(), true);

  // Hidden composers (display: none, 0x0 rect, [hidden] ancestor) with text are ignored
  composers = [
    makeComposer({ textContent: "draft 1", style: { display: "none", visibility: "visible" } }),
    makeComposer({ textContent: "draft 2", rect: { width: 0, height: 0 } }),
    makeComposer({ textContent: "draft 3", hiddenAncestor: true }),
    makeComposer({ tagName: "TEXTAREA", value: "draft 4", style: { display: "none" } }),
  ];
  assert.equal(env.goofy.hasUnsentDraft(), false);

  // Visible textarea with whitespace-only vs non-whitespace value
  composers = [makeComposer({ tagName: "TEXTAREA", value: "   \n " })];
  assert.equal(env.goofy.hasUnsentDraft(), false);

  composers = [makeComposer({ tagName: "TEXTAREA", value: "  draft text " })];
  assert.equal(env.goofy.hasUnsentDraft(), true);
});

test("checkForNewMessages prunes threadSnapshots beyond MAX_THREAD_SNAPSHOTS while keeping current threads", () => {
  const env = createFakeEnvironment({ threads: [] });
  assert.equal(env.goofy.MAX_THREAD_SNAPSHOTS, 500);

  // Empty initial run (threadSnapshots === null) never crashes
  assert.doesNotThrow(() => env.goofy.checkForNewMessages());
  assert.equal(env.goofy.threadSnapshots, null);

  // Seed 500 threads (/messages/t/0 .. /messages/t/499)
  const initialThreads = Array.from({ length: 500 }, (_, i) => ({
    href: `/messages/t/${i}`,
    name: `User ${i}`,
    snippet: `msg ${i}`,
    unread: false,
  }));
  env.setThreads(initialThreads);
  env.goofy.checkForNewMessages();
  assert.equal(env.goofy.threadSnapshots.size, 500);

  // Visible batch retains oldest-inserted /messages/t/0 and adds 10 new threads
  const nextThreads = [
    { href: "/messages/t/0", name: "User 0", snippet: "still here", unread: false },
    ...Array.from({ length: 10 }, (_, i) => ({
      href: `/messages/t/${500 + i}`,
      name: `User ${500 + i}`,
      snippet: `new ${500 + i}`,
      unread: false,
    })),
  ];
  env.setThreads(nextThreads);
  env.goofy.checkForNewMessages();

  assert.equal(env.goofy.threadSnapshots.size, 500);
  assert.equal(env.goofy.threadSnapshots.has("/messages/t/0"), true);
  for (let i = 1; i <= 10; i += 1) {
    assert.equal(env.goofy.threadSnapshots.has(`/messages/t/${i}`), false);
  }
  assert.equal(env.goofy.threadSnapshots.has("/messages/t/11"), true);
  for (let i = 500; i < 510; i += 1) {
    assert.equal(env.goofy.threadSnapshots.has(`/messages/t/${i}`), true);
  }

  // Empty visible thread list when threadSnapshots exceeds MAX_THREAD_SNAPSHOTS prunes cleanly
  env.goofy.threadSnapshots.set("/messages/t/extra", { threadKey: "/messages/t/extra", snippet: "" });
  assert.equal(env.goofy.threadSnapshots.size, 501);
  env.setThreads([]);
  assert.doesNotThrow(() => env.goofy.checkForNewMessages());
  assert.equal(env.goofy.threadSnapshots.size, 500);
  assert.equal(env.goofy.threadSnapshots.has("/messages/t/0"), false);
  assert.equal(env.goofy.threadSnapshots.has("/messages/t/extra"), true);
});

test("getTrafficLightsBounds scales overlap thresholds with zoom and stops 2x refresh churn", () => {
  let insetValue = "19px";
  const docEl = {
    style: {
      getPropertyValue(prop) {
        return prop === "--goofy-traffic-lights-inset" ? insetValue : "";
      },
    },
    classList: { contains: () => false },
  };

  const trackers = createMarkerTrackers();
  const row = trackers.track(createTrackedNode("DIV"));
  const heading = createTrackedNode("H1", { parentElement: row });
  const backBtn = trackers.track(createTrackedNode("BUTTON", { parentElement: row }));
  let btnRect = { left: 19, top: 10, width: 28, height: 28 };
  let headingRect = { left: 35, top: 10, width: 120, height: 24 };
  let markCalls = 0;

  row.getBoundingClientRect = () => ({ left: 0, top: 0, width: 320, height: 48 });
  row.contains = (node) => node === row || node === heading || node === backBtn;
  heading.getBoundingClientRect = () => headingRect;
  backBtn.getBoundingClientRect = () => btnRect;

  const nav = {
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 320, height: 700 }),
    querySelectorAll(sel) {
      if (sel === "header") return [];
      if (sel === 'h1, h2, [role="heading"]') return [heading];
      if (sel === '[role="button"], button, a') return [backBtn];
      return [];
    },
  };
  row.parentElement = nav;

  const env = createFakeEnvironment({
    documentElement: docEl,
    allElements: { '[role="navigation"]': [nav] },
    markedHeaders: trackers.markedHeaders,
    markedLightboxControls: trackers.markedLightboxControls,
    contains: (el) => el === row || el === heading || el === backBtn,
  });

  // 2.0x zoom (inset=19 -> maxLeft=17, maxTop=26)
  assert.deepEqual(
    { ...env.goofy.getTrafficLightsBounds() },
    { inset: 19, maxLeft: 17, maxTop: 26 },
  );

  const origMark = env.goofy.markSidebarHeader.bind(env.goofy);
  env.goofy.markSidebarHeader = () => {
    markCalls += 1;
    return origMark();
  };

  const handle = env.goofy.observeSidebarHeader();
  assert.equal(markCalls, 1);

  // Shifted controls at left=19 / left=35 must NOT re-trigger refresh at 2.0x zoom
  env.findRootAttrObserver().fire();
  assert.equal(markCalls, 1);

  // 0.5x zoom (inset=76 -> maxLeft=74, maxTop=104): button at left=50, top=70 IS caught
  insetValue = "76px";
  assert.deepEqual(
    { ...env.goofy.getTrafficLightsBounds() },
    { inset: 76, maxLeft: 74, maxTop: 104 },
  );
  headingRect = { left: 100, top: 10, width: 120, height: 24 };
  btnRect = { left: 50, top: 70, width: 28, height: 28 };
  env.findRootAttrObserver().fire();
  assert.equal(markCalls, 2);
  assert.equal(row.getAttribute("data-goofy-header"), "true");

  // Default fallback when CSS var is unset
  insetValue = "";
  assert.deepEqual(
    { ...env.goofy.getTrafficLightsBounds() },
    { inset: 38, maxLeft: 36, maxTop: 52 },
  );

  handle.disconnect();
});

test("focusSearch, newMessage, navigateToThread, and getSurfaceBackgroundColor prefer visible elements", () => {
  const hiddenBanner = {};
  const makeEl = ({ visible = true, inBanner = false, href = null } = {}) => {
    let clicks = 0;
    let focuses = 0;
    return {
      get clicks() {
        return clicks;
      },
      get focuses() {
        return focuses;
      },
      getAttribute(attr) {
        return attr === "href" ? href : null;
      },
      closest(sel) {
        return inBanner && sel === '[role="banner"]' ? hiddenBanner : null;
      },
      getBoundingClientRect() {
        return visible ? { width: 100, height: 32 } : { width: 0, height: 0 };
      },
      click() {
        clicks += 1;
      },
      focus() {
        focuses += 1;
      },
    };
  };

  // Search: hidden input only -> does nothing; hidden + visible -> focuses visible only
  const hiddenSearch = makeEl({ inBanner: true });
  const visibleSearch = makeEl({ visible: true });
  let searchList = [hiddenSearch];

  const hiddenNew = makeEl({ visible: false, href: "/messages/new/" });
  const visibleNew = makeEl({ visible: true, href: "/messages/new/" });
  let newList = [hiddenNew, visibleNew];

  const hiddenThread = makeEl({ visible: false, href: "/messages/t/42" });
  const visibleThread = makeEl({ visible: true, href: "/messages/t/42" });
  let linkList = [hiddenThread, visibleThread];

  const hiddenNav = makeEl({ inBanner: true });
  const visibleNav = makeEl({ visible: true });

  const env = createFakeEnvironment({
    allElements: {
      get '[role="navigation"] input[type="search"]'() {
        return searchList;
      },
      get 'a[href="/messages/new/"]'() {
        return newList;
      },
      get "a[href]"() {
        return linkList;
      },
      '[role="navigation"]': [hiddenNav, visibleNav],
    },
    computedStyles: (el) => {
      if (el === hiddenNav) return { backgroundColor: "rgb(1, 2, 3)" };
      if (el === visibleNav) return { backgroundColor: "rgb(37, 39, 40)" };
      return { display: "block", visibility: "visible", backgroundColor: "transparent" };
    },
  });

  // getSurfaceBackgroundColor skips hidden [role="banner"] nav
  assert.equal(env.goofy.getSurfaceBackgroundColor(), "rgb(37, 39, 40)");

  // focusSearch ignores hidden input
  env.goofy.focusSearch();
  assert.equal(hiddenSearch.clicks, 0);
  assert.equal(hiddenSearch.focuses, 0);

  // focusSearch focuses visible input when both exist
  searchList = [hiddenSearch, visibleSearch];
  env.goofy.focusSearch();
  assert.equal(hiddenSearch.focuses, 0);
  assert.equal(visibleSearch.clicks, 1);
  assert.equal(visibleSearch.focuses, 1);

  // newMessage prefers visible link; falls back to hidden SPA link without changing location.href
  env.goofy.newMessage();
  assert.equal(visibleNew.clicks, 1);
  assert.equal(hiddenNew.clicks, 0);

  newList = [hiddenNew];
  const initialHref = env.location.href;
  env.goofy.newMessage();
  assert.equal(hiddenNew.clicks, 1);
  assert.equal(env.location.href, initialHref);

  // navigateToThread prefers visible link; falls back to hidden SPA link without changing location.href
  env.goofy.navigateToThread("/messages/t/42");
  assert.equal(visibleThread.clicks, 1);
  assert.equal(hiddenThread.clicks, 0);

  linkList = [hiddenThread];
  env.goofy.navigateToThread("/messages/t/42");
  assert.equal(hiddenThread.clicks, 1);
  assert.equal(env.location.href, initialHref);
});

test("observeSidebarHeader pauses polling while hidden, refreshes on visibilitychange, and bursts on main/dialog clicks", () => {
  const trackers = createMarkerTrackers();
  const header = trackers.track(createTrackedNode("HEADER"));
  header.getBoundingClientRect = () => ({ left: 0, top: 0, width: 320, height: 48 });
  const nav = {
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 320, height: 700 }),
    querySelectorAll: (sel) => (sel === "header" ? [header] : []),
  };

  let markCalls = 0;
  const env = createFakeEnvironment({
    allElements: { '[role="navigation"]': [nav] },
    markedHeaders: trackers.markedHeaders,
    markedLightboxControls: trackers.markedLightboxControls,
    enableEvents: true,
    hidden: true,
    contains: (el) => el === header,
  });

  const origMark = env.goofy.markSidebarHeader.bind(env.goofy);
  env.goofy.markSidebarHeader = () => {
    markCalls += 1;
    return origMark();
  };

  const handle = env.goofy.observeSidebarHeader();
  assert.equal(markCalls, 1);

  // 500ms interval skips refreshes while document.hidden is true
  env.location.href = "https://www.facebook.com/marketplace/";
  env.runIntervals();
  assert.equal(markCalls, 1);

  // visibilitychange with document.hidden === false refreshes immediately
  env.setHidden(false);
  env.dispatchDocEvent("visibilitychange", {});
  assert.equal(markCalls, 2);

  // Clicks inside [role="main"] and [role="dialog"] schedule refresh bursts
  env.dispatchDocClick({ closest: (sel) => (sel.includes('[role="main"]') ? {} : null) });
  env.flushTimeouts();
  assert.ok(markCalls > 2);

  const afterMain = markCalls;
  env.dispatchDocClick({ closest: (sel) => (sel.includes('[role="dialog"]') ? {} : null) });
  env.flushTimeouts();
  assert.ok(markCalls > afterMain);

  // disconnect removes both click and visibilitychange listeners
  handle.disconnect();
  assert.equal(env.getDocListenerCount(), 0);
});

test("markSidebarHeader measured fallback shifts positioned controls, skips scrolled-off/fullscreen, and prevents 500ms loops", () => {
  const trackers = createMarkerTrackers();
  let isFullScreen = false;
  let extraControl = null;

  const docEl = {
    style: { getPropertyValue: () => "" },
    classList: { contains: (cls) => cls === "goofy-fullscreen" && isFullScreen },
  };

  const header = trackers.track(createTrackedNode("HEADER"));
  const absLeftZero = trackers.track(createTrackedNode("BUTTON", { parentElement: header }));
  const absLeftAuto = trackers.track(createTrackedNode("BUTTON", { parentElement: header }));
  const scrolledOff = trackers.track(createTrackedNode("BUTTON", { parentElement: header }));
  const unmovable = trackers.track(createTrackedNode("BUTTON", { parentElement: header }));
  const newlyMounted = trackers.track(createTrackedNode("BUTTON", { parentElement: header }));

  header.getBoundingClientRect = () => ({ left: 0, top: 0, width: 320, height: 48, bottom: 48 });
  header.contains = (node) =>
    node === header ||
    node === absLeftZero ||
    node === absLeftAuto ||
    node === scrolledOff ||
    node === unmovable ||
    node === newlyMounted;
  absLeftZero.getBoundingClientRect = () => ({ left: 0, top: 8, width: 28, height: 28, bottom: 36 });
  absLeftAuto.getBoundingClientRect = () => ({ left: 38, top: 8, width: 28, height: 28, bottom: 36 });
  scrolledOff.getBoundingClientRect = () => ({ left: 0, top: -40, width: 28, height: 28, bottom: -12 });
  unmovable.getBoundingClientRect = () => ({ left: 0, top: 8, width: 28, height: 28, bottom: 36 });
  newlyMounted.getBoundingClientRect = () => ({ left: 4, top: 10, width: 28, height: 28, bottom: 38 });

  let controls = [absLeftZero, absLeftAuto, scrolledOff];
  const nav = {
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 320, height: 700, bottom: 700 }),
    querySelectorAll(sel) {
      if (sel === "header") return [header];
      if (sel === '[role="button"], button, a') return extraControl ? [...controls, extraControl] : controls;
      return [];
    },
  };
  header.parentElement = nav;

  let markCalls = 0;
  const env = createFakeEnvironment({
    documentElement: docEl,
    allElements: { '[role="navigation"]': [nav] },
    markedHeaders: trackers.markedHeaders,
    markedLightboxControls: trackers.markedLightboxControls,
    computedStyles: (el) => {
      if (el === header) return { display: "block", visibility: "visible", paddingLeft: "38px", position: "static" };
      if (el === absLeftZero || el === absLeftAuto || el === unmovable || el === newlyMounted) {
        return { display: "block", visibility: "visible", position: "absolute", marginLeft: "0px" };
      }
      return { display: "block", visibility: "visible", position: "static", marginLeft: "0px" };
    },
    contains: (el) =>
      el === header ||
      el === absLeftZero ||
      el === absLeftAuto ||
      el === scrolledOff ||
      el === unmovable ||
      el === newlyMounted,
  });

  const origMark = env.goofy.markSidebarHeader.bind(env.goofy);
  env.goofy.markSidebarHeader = () => {
    markCalls += 1;
    return origMark();
  };

  const handle = env.goofy.observeSidebarHeader();
  assert.equal(markCalls, 1);
  assert.equal(header.getAttribute("data-goofy-header"), "true");
  assert.equal(absLeftZero.getAttribute("data-goofy-lightbox-control"), "true");
  assert.equal(absLeftZero.getAttribute("data-goofy-header"), null);
  assert.equal(absLeftAuto.getAttribute("data-goofy-lightbox-control"), null);
  assert.equal(scrolledOff.getAttribute("data-goofy-lightbox-control"), null);

  // Fullscreen skips fallback margin marking and clears previously applied lightbox markers
  isFullScreen = true;
  env.goofy.markSidebarHeader();
  assert.equal(absLeftZero.getAttribute("data-goofy-lightbox-control"), null);
  isFullScreen = false;
  markCalls = 0;

  // Unmovable control stays at left=0: initial refresh runs once, repeated checks do NOT loop
  controls = [unmovable];
  env.triggerStructuralMutation([{ target: nav, addedNodes: [unmovable], removedNodes: [] }]);
  env.flushTimeouts();
  assert.equal(markCalls, 1);
  assert.equal(unmovable.getAttribute("data-goofy-lightbox-control"), "true");
  env.triggerStructuralMutation([{ target: nav, addedNodes: [unmovable], removedNodes: [] }]);
  env.flushTimeouts();
  assert.equal(markCalls, 1);

  // Newly mounted uncovered control DOES trigger a refresh
  extraControl = newlyMounted;
  env.triggerStructuralMutation([{ target: nav, addedNodes: [newlyMounted], removedNodes: [] }]);
  env.flushTimeouts();
  assert.equal(markCalls, 2);
  assert.equal(newlyMounted.getAttribute("data-goofy-lightbox-control"), "true");
  handle.disconnect();

  // Visible container with no eligible header/control must not spin refreshes
  const emptyTrackers = createMarkerTrackers();
  const emptyMain = {
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 480, height: 700, bottom: 700 }),
    querySelectorAll: () => [],
  };
  let emptyMarkCalls = 0;
  const emptyEnv = createFakeEnvironment({
    allElements: { '[role="main"]': [emptyMain] },
    markedHeaders: emptyTrackers.markedHeaders,
    markedLightboxControls: emptyTrackers.markedLightboxControls,
  });
  const origEmptyMark = emptyEnv.goofy.markSidebarHeader.bind(emptyEnv.goofy);
  emptyEnv.goofy.markSidebarHeader = () => {
    emptyMarkCalls += 1;
    return origEmptyMark();
  };
  const emptyHandle = emptyEnv.goofy.observeSidebarHeader();
  assert.equal(emptyEnv.intervals.length, 0);
  assert.equal(emptyMarkCalls, 1);
  emptyEnv.triggerStructuralMutation([{ target: emptyMain, addedNodes: [{ nodeType: 1 }], removedNodes: [] }]);
  emptyEnv.flushTimeouts();
  emptyEnv.triggerStructuralMutation([{ target: emptyMain, addedNodes: [{ nodeType: 1 }], removedNodes: [] }]);
  emptyEnv.flushTimeouts();
  assert.equal(emptyMarkCalls, 1);
  emptyHandle.disconnect();
});

test("observeSidebarHeader deduplicates click refresh bursts without starving early 50ms refresh", () => {
  const trackers = createMarkerTrackers();
  const header = trackers.track(createTrackedNode("HEADER"));
  header.getBoundingClientRect = () => ({ left: 0, top: 0, width: 320, height: 48, bottom: 48 });
  const nav = {
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 320, height: 700, bottom: 700 }),
    querySelectorAll: (sel) => (sel === "header" ? [header] : []),
  };

  let markCalls = 0;
  const env = createFakeEnvironment({
    allElements: { '[role="navigation"]': [nav] },
    markedHeaders: trackers.markedHeaders,
    markedLightboxControls: trackers.markedLightboxControls,
    enableEvents: true,
    contains: (el) => el === header,
  });

  const origMark = env.goofy.markSidebarHeader.bind(env.goofy);
  env.goofy.markSidebarHeader = () => {
    markCalls += 1;
    return origMark();
  };

  const handle = env.goofy.observeSidebarHeader();
  assert.equal(markCalls, 1);

  const mainTarget = { closest: (sel) => (sel.includes('[role="main"]') ? {} : null) };
  env.dispatchDocClick(mainTarget);
  const activeAfterFirst = env.timeouts.filter((t) => !t.cleared);
  assert.equal(activeAfterFirst.length, 3);
  const firstEarlyTimer = activeAfterFirst.find((t) => t.ms === 50);
  assert.ok(firstEarlyTimer);

  // Second and third rapid clicks replace trailing [250, 600] timers without clearing early 50ms timer
  env.dispatchDocClick(mainTarget);
  env.dispatchDocClick(mainTarget);
  const activeAfterThird = env.timeouts.filter((t) => !t.cleared);
  assert.equal(activeAfterThird.length, 3);
  assert.equal(firstEarlyTimer.cleared, false);
  assert.deepEqual(
    activeAfterThird.map((t) => t.ms).sort((a, b) => a - b),
    [50, 250, 600],
  );

  // Flush runs all 3 refreshes (initial 1 + 3 burst = 4)
  env.flushTimeouts();
  assert.equal(markCalls, 4);

  // Disconnect cancels pending burst timers
  env.dispatchDocClick(mainTarget);
  assert.equal(env.timeouts.filter((t) => !t.cleared).length, 3);
  handle.disconnect();
  assert.equal(env.timeouts.filter((t) => !t.cleared).length, 0);
});

test("observe attaches immediately via mountObserver on DOM mount and skips visibility layout checks while hidden", () => {
  let layoutReads = 0;
  let visible = true;
  const grid = {
    getBoundingClientRect() {
      layoutReads += 1;
      return visible
        ? { left: 0, top: 0, width: 320, height: 600 }
        : { left: 0, top: 0, width: 0, height: 0 };
    },
  };
  let grids = [];
  let inDom = true;

  const env = createFakeEnvironment({
    allElements: {
      get '[role="navigation"] [role="grid"]'() {
        return grids;
      },
    },
    contains: (el) => inDom && el === grid,
    enableEvents: true,
    hidden: false,
  });

  let setupCount = 0;
  const handle = env.goofy.observe('[role="navigation"] [role="grid"]', () => {}, {
    onSetup: () => {
      setupCount += 1;
    },
  });

  // Waiting via mountObserver + fallback timer
  assert.equal(setupCount, 0);
  assert.equal(env.observers.length, 1);
  const mountObs = env.observers[0];
  assert.equal(mountObs.disconnected, false);
  assert.equal(env.timeouts.filter((t) => !t.cleared).length, 1);

  // DOM mounts grid -> mountObserver attaches immediately without waiting for timeout
  grids = [grid];
  mountObs.fire();
  assert.equal(setupCount, 1);
  assert.equal(mountObs.disconnected, true);
  assert.equal(env.timeouts.filter((t) => !t.cleared).length, 0);

  // When document.hidden is true, removalTimer checks document.contains only (0 layout reads)
  env.setHidden(true);
  const readsBeforeHidden = layoutReads;
  env.runIntervals();
  env.runIntervals();
  assert.equal(layoutReads, readsBeforeHidden);

  // When unhidden and element became display:none, visibilitychange immediately re-attaches
  visible = false;
  env.setHidden(false);
  env.dispatchDocEvent("visibilitychange", {});
  assert.ok(layoutReads > readsBeforeHidden);
  assert.equal(env.observers[1].disconnected, true);

  handle.disconnect();
  assert.equal(env.getDocListenerCount(), 0);
});

test("init grid mutations update badge and notifications without re-running markSidebarHeader", () => {
  const env = createFakeEnvironment({
    threads: [{ href: "/messages/t/1", name: "Alice", snippet: "hi", unread: false }],
  });

  let markCalls = 0;
  const origMark = env.goofy.markSidebarHeader.bind(env.goofy);
  env.goofy.markSidebarHeader = () => {
    markCalls += 1;
    return origMark();
  };

  const handle = env.goofy.init();
  const callsAfterInit = markCalls;
  assert.ok(callsAfterInit >= 1);

  // Grid text/timestamp mutation runs message/badge check without triggering markSidebarHeader again
  env.setThreads([{ href: "/messages/t/1", name: "Alice", snippet: "new ping", unread: true }]);
  env.findGridObserver().fire();
  env.flushTimeouts();
  assert.equal(markCalls, callsAfterInit);
  assert.equal(notifications(env.messages).length, 1);
  assert.deepEqual(badges(env.messages), [
    { type: "badge", count: 0 },
    { type: "badge", count: 1 },
  ]);

  handle.disconnect();
});

test("zero-polling layout watchers ignore grid/textbox mutations, prune grid subtrees, and respond to notifyLayoutChange", () => {
  let gridControlRectReads = 0;
  const gridButton = {
    matches: (sel) => sel.includes("button") || sel.includes('[role="button"]'),
    getBoundingClientRect() {
      gridControlRectReads += 1;
      return { left: 0, top: 0, width: 32, height: 32 };
    },
    children: [],
  };
  const gridNode = {
    matches: (sel) => sel.includes('[role="grid"]'),
    children: [gridButton],
  };
  const headerBackBtn = {
    matches: (sel) => sel.includes("button") || sel.includes('[role="button"]'),
    getBoundingClientRect: () => ({ left: 8, top: 10, width: 28, height: 28 }),
    children: [],
  };
  const headerDiv = {
    matches: () => false,
    children: [headerBackBtn],
  };
  const nav = {
    matches: (sel) => sel.includes('[role="navigation"]'),
    querySelectorAll: () => [headerBackBtn, gridButton],
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 360, height: 700 }),
    children: [headerDiv, gridNode],
  };

  const env = createFakeEnvironment({
    allElements: { '[role="navigation"]': [nav] },
    enableEvents: true,
  });

  // Subtree-pruning walker returns headerBackBtn and never touches gridButton inside [role="grid"]
  const controls = env.goofy.queryControlsOutside(nav, '[role="grid"], [role="tablist"]');
  assert.equal(controls.length, 1);
  assert.equal(controls[0], headerBackBtn);
  assert.equal(gridControlRectReads, 0);

  let markCalls = 0;
  const origMark = env.goofy.markSidebarHeader.bind(env.goofy);
  env.goofy.markSidebarHeader = () => {
    markCalls += 1;
    return origMark();
  };

  const handle = env.goofy.observeSidebarHeader();
  assert.equal(env.intervals.length, 0);
  assert.equal(markCalls, 1);

  // Mutations inside [role="grid"] or [role="textbox"] schedule zero layout refresh timers
  const gridTarget = { closest: (sel) => (sel.includes('[role="grid"]') ? gridNode : null) };
  const textNodeOnly = { target: nav, addedNodes: [{ nodeType: 3 }], removedNodes: [] };
  env.triggerStructuralMutation([
    { target: gridTarget, addedNodes: [{ nodeType: 1 }], removedNodes: [] },
    textNodeOnly,
  ]);
  assert.equal(env.timeouts.filter((t) => !t.cleared).length, 0);
  assert.equal(markCalls, 1);

  // Native URL KVO hook notifyLayoutChange() immediately checks and schedules refresh burst on SPA route change
  env.location.href = "https://www.facebook.com/marketplace/";
  env.goofy.notifyLayoutChange();
  assert.equal(markCalls, 2);
  assert.equal(env.timeouts.filter((t) => !t.cleared).length, 3);

  handle.disconnect();
  assert.equal(env.timeouts.filter((t) => !t.cleared).length, 0);
  assert.equal(env.intervals.length, 0);
});

test("atDocumentStart init ignores BigPipe script/style chunks, marks FCP header early without theme flash, and upgrades cleanly on DOMContentLoaded", () => {
  const trackers = createMarkerTrackers();
  const docEl = { id: "html" };
  const body = { id: "body", parentElement: docEl };
  const header = trackers.track(createTrackedNode("HEADER"));
  header.getBoundingClientRect = () => ({ left: 0, top: 0, width: 360, height: 49 });
  const nav = {
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 360, height: 700 }),
    querySelectorAll: (sel) => (sel === "header" ? [header] : []),
  };
  let navMounted = false;

  const env = createFakeEnvironment({
    documentElement: docEl,
    body,
    readyState: "loading",
    enableEvents: true,
    enableWindowEvents: true,
    allElements: {
      get '[role="navigation"]'() {
        return navMounted ? [nav] : [];
      },
    },
    markedHeaders: trackers.markedHeaders,
    markedLightboxControls: trackers.markedLightboxControls,
    computedStyles: new Map([[body, { backgroundColor: "rgb(255, 255, 255)" }]]),
    threads: [{ href: "/messages/t/1", name: "Alice", snippet: "hi", unread: true }],
  });

  const handle = env.goofy.init();
  // Drag (mousedown + dblclick) + DOMContentLoaded listener active immediately
  assert.equal(env.getDocListenerCount(), 3);
  assert.equal(env.findGridObserver(), undefined);
  assert.equal(env.intervals.length, 0);

  // Streaming <script>, <style>, <link>, <meta> chunks during BigPipe schedule 0 early layout timers
  const earlyObs = env.observers[0];
  assert.ok(earlyObs && !earlyObs.disconnected);
  earlyObs.fire([
    {
      target: docEl,
      addedNodes: [
        { nodeType: 1, tagName: "SCRIPT" },
        { nodeType: 1, tagName: "LINK" },
        { nodeType: 1, tagName: "STYLE" },
        { nodeType: 1, tagName: "META" },
      ],
      removedNodes: [],
    },
  ]);
  assert.equal(env.timeouts.filter((t) => !t.cleared).length, 0);
  assert.equal(header.getAttribute("data-goofy-header"), null);

  // Visual FCP sidebar node arrives before DOMContentLoaded -> header padded early, no premature white theme flash
  navMounted = true;
  earlyObs.fire([
    {
      target: body,
      addedNodes: [{ nodeType: 1, tagName: "DIV" }],
      removedNodes: [],
    },
  ]);
  assert.equal(env.timeouts.filter((t) => !t.cleared).length, 1);
  env.flushTimeouts();
  assert.equal(header.getAttribute("data-goofy-header"), "true");
  assert.equal(themes(env.messages).length, 0);

  // DOMContentLoaded transitions cleanly to full init without duplicating drag listeners
  env.setReadyState("interactive");
  env.dispatchDocEvent("DOMContentLoaded", {});
  assert.equal(earlyObs.disconnected, true);
  assert.ok(env.findGridObserver(), "grid observer attached on DOMContentLoaded");
  assert.deepEqual(themes(env.messages), [
    { type: "theme", backgroundColor: "rgb(255, 255, 255)" },
  ]);
  // Drag listeners (2) + click (1) + header visibilitychange (1) + grid visibilitychange (1) = 5 (no duplicate drag)
  assert.equal(env.getDocListenerCount(), 5);
  assert.equal(env.intervals.length, 0);

  handle.disconnect();
  assert.equal(env.observers.every((o) => o.disconnected), true);
  assert.equal(env.resizeObservers.every((o) => o.disconnected), true);
  assert.equal(env.getDocListenerCount(), 0);
  assert.equal(env.getWindowListenerCount(), 0);
});

test("atDocumentStart init disconnect before DOMContentLoaded cancels early observers and ignores later DOMContentLoaded", () => {
  const docEl = { id: "html" };
  const env = createFakeEnvironment({
    documentElement: docEl,
    readyState: "loading",
    enableEvents: true,
    enableWindowEvents: true,
  });

  const handle = env.goofy.init();
  assert.equal(env.getDocListenerCount(), 3);
  handle.disconnect();
  assert.equal(env.getDocListenerCount(), 0);
  assert.equal(env.observers.every((o) => o.disconnected), true);

  // Late DOMContentLoaded after disconnect must not start full init
  env.setReadyState("interactive");
  env.dispatchDocEvent("DOMContentLoaded", {});
  assert.equal(env.findGridObserver(), undefined);
  assert.equal(env.getDocListenerCount(), 0);
});
