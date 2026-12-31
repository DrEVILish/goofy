window.__GOOFY = {
  ALT_TEXT_TO_EMOJI: {
    "(Y)": "👍",
    "❤": "❤️",
  },

  IGNORED_SNIPPET_PREFIXES: ["You sent an attachment.", "You: "],

  TOP_LEFT_CONTROL_SELECTOR: '[role="button"], button, a',

  MAX_THREAD_SNAPSHOTS: 500,

  INTERACTIVE_DRAG_EXCLUDE_SELECTOR: [
    "a",
    "button",
    "input",
    "textarea",
    "select",
    "option",
    "label",
    "summary",
    "details",
    "img",
    "video",
    "audio",
    "canvas",
    "iframe",
    "object",
    "embed",
    "svg",
    '[contenteditable="true"]',
    '[contenteditable=""]',
    '[draggable="true"]',
    '[tabindex]:not([tabindex="-1"])',
    '[role="button"]',
    '[role="link"]',
    '[role="tab"]',
    '[role="textbox"]',
    '[role="searchbox"]',
    '[role="combobox"]',
    '[role="listbox"]',
    '[role="option"]',
    '[role="menu"]',
    '[role="menuitem"]',
    '[role="menuitemcheckbox"]',
    '[role="menuitemradio"]',
    '[role="checkbox"]',
    '[role="radio"]',
    '[role="switch"]',
    '[role="slider"]',
    '[role="treeitem"]',
    '[role="img"]',
  ].join(", "),

  NON_DRAG_CURSORS: new Set([
    "pointer",
    "text",
    "vertical-text",
    "grab",
    "grabbing",
    "move",
    "all-scroll",
    "col-resize",
    "row-resize",
    "ew-resize",
    "ns-resize",
    "nesw-resize",
    "nwse-resize",
    "n-resize",
    "s-resize",
    "e-resize",
    "w-resize",
    "ne-resize",
    "nw-resize",
    "se-resize",
    "sw-resize",
    "zoom-in",
    "zoom-out",
    "crosshair",
    "cell",
  ]),

  threadSnapshots: null,
  lastBadgeCount: null,
  lastThemeColor: null,
  hasReportedThreadsHealth: false,
  lastMarkedHeaders: null,
  lastMarkedLightboxControls: null,

  postToNative: function (message) {
    if (
      window.webkit &&
      window.webkit.messageHandlers &&
      window.webkit.messageHandlers.goofy
    ) {
      window.webkit.messageHandlers.goofy.postMessage(message);
    }
  },

  getTextWithImageAlts: function (element) {
    if (!element) return "";

    let result = "";
    for (const node of element.childNodes) {
      if (node.nodeType === Node.TEXT_NODE) {
        result += node.textContent;
      } else if (node.nodeType === Node.ELEMENT_NODE) {
        // Skip screen-reader-only elements (e.g. "Ungelesene Nachricht:")
        if (node.classList.contains("x1i1rx1s")) continue;
        if (node.tagName === "IMG") {
          const alt = node.alt || "";
          result += this.ALT_TEXT_TO_EMOJI[alt] || alt;
        } else {
          result += this.getTextWithImageAlts(node);
        }
      }
    }
    return result;
  },

  log: function (message) {
    const timestamp = new Date().toISOString();
    const logEntry = `[${timestamp}] ${message}`;
    console.log(`[Goofy] ${logEntry}`);
    this.postToNative({ type: "log", message: logEntry });
  },

  // --- Reusable observer that re-attaches when the element is removed ---

  observe: function (selector, callback, options = {}) {
    const {
      subtree = true,
      childList = true,
      characterData = false,
      retryInterval = undefined,
      debounceMs = 0,
      removalCheckInterval = 2000,
      onSetup = null,
      onRemove = null,
    } = options;

    const retryBackoff = [250, 500, 1000, 3000];
    let retryAttempt = 0;
    let contentObserver = null;
    let mountObserver = null;
    let visibilityHandler = null;
    let removalTimer = null;
    let retryTimer = null;
    let debounceTimer = null;
    let stopped = false;

    const disconnectMountObserver = () => {
      if (mountObserver) {
        mountObserver.disconnect();
        mountObserver = null;
      }
    };

    const removeVisibilityListener = () => {
      if (
        visibilityHandler &&
        typeof document.removeEventListener === "function"
      ) {
        document.removeEventListener(
          "visibilitychange",
          visibilityHandler,
          false,
        );
      }
      visibilityHandler = null;
    };

    const clearTimers = () => {
      if (retryTimer !== null) {
        clearTimeout(retryTimer);
        retryTimer = null;
      }
      if (debounceTimer !== null) {
        clearTimeout(debounceTimer);
        debounceTimer = null;
      }
      if (removalTimer !== null) {
        clearInterval(removalTimer);
        removalTimer = null;
      }
    };

    const triggerCallback = (element) => {
      if (stopped) return;
      if (debounceMs > 0) {
        if (debounceTimer !== null) clearTimeout(debounceTimer);
        debounceTimer = setTimeout(() => {
          debounceTimer = null;
          if (!stopped) callback(element);
        }, debounceMs);
      } else {
        callback(element);
      }
    };

    const setup = () => {
      if (stopped) return;
      const element = this.findVisibleElement(selector);
      if (!element) {
        const mountRoot = document.body || document.documentElement;
        if (!mountObserver && mountRoot && typeof MutationObserver === "function") {
          mountObserver = new MutationObserver(() => {
            if (stopped) return;
            if (this.findVisibleElement(selector)) {
              disconnectMountObserver();
              if (retryTimer !== null) {
                clearTimeout(retryTimer);
                retryTimer = null;
              }
              setup();
            }
          });
          mountObserver.observe(mountRoot, { childList: true, subtree: true });
        }
        const delay =
          typeof retryInterval === "number"
            ? retryInterval
            : retryBackoff[Math.min(retryAttempt, retryBackoff.length - 1)];
        retryAttempt += 1;
        this.log(`observe(${selector}): not found, retrying in ${delay}ms`);
        retryTimer = setTimeout(() => {
          retryTimer = null;
          setup();
        }, delay);
        return;
      }

      disconnectMountObserver();
      retryAttempt = 0;
      this.log(`observe(${selector}): attached`);
      if (onSetup) onSetup(element);

      contentObserver?.disconnect();
      contentObserver = new MutationObserver(() => triggerCallback(element));
      contentObserver.observe(element, { subtree, childList, characterData });

      const reattach = () => {
        this.log(`observe(${selector}): removed or hidden, re-attaching`);
        clearTimers();
        removeVisibilityListener();
        contentObserver?.disconnect();
        contentObserver = null;
        if (onRemove) onRemove();
        setup();
      };

      removeVisibilityListener();
      if (typeof document.addEventListener === "function") {
        visibilityHandler = () => {
          if (stopped || document.hidden) return;
          if (!document.contains(element) || !this.isElementVisible(element)) {
            reattach();
          }
        };
        document.addEventListener("visibilitychange", visibilityHandler, false);
      }

      if (removalTimer !== null) clearInterval(removalTimer);
      removalTimer = setInterval(() => {
        const removed = !document.contains(element);
        const hidden = !removed && !document.hidden && !this.isElementVisible(element);
        if (removed || hidden) {
          reattach();
        }
      }, removalCheckInterval);
    };

    setup();

    return {
      disconnect: () => {
        stopped = true;
        clearTimers();
        disconnectMountObserver();
        removeVisibilityListener();
        contentObserver?.disconnect();
        contentObserver = null;
      },
    };
  },

  queryAll: function (root, selector) {
    if (!root) return [];
    if (typeof root.querySelectorAll === "function") {
      return Array.from(root.querySelectorAll(selector));
    }
    if (typeof root.querySelector === "function") {
      const el = root.querySelector(selector);
      return el ? [el] : [];
    }
    return [];
  },

  isElementVisible: function (element) {
    if (!element) return false;
    if (element.closest?.('[role="banner"]')) return false;
    if (element.closest?.("[hidden]")) return false;
    if (typeof element.getBoundingClientRect === "function") {
      const rect = element.getBoundingClientRect();
      if (!(rect.width > 0 && rect.height > 0)) return false;
      if (typeof getComputedStyle === "function") {
        const style = getComputedStyle(element);
        if (style?.display === "none" || style?.visibility === "hidden") {
          return false;
        }
      }
      return true;
    }
    if (typeof getComputedStyle === "function") {
      let current = element;
      while (current) {
        const style = getComputedStyle(current);
        if (style?.display === "none" || style?.visibility === "hidden") {
          return false;
        }
        current = current.parentElement || null;
      }
    }
    return true;
  },

  findVisibleElement: function (selector) {
    const matches = this.queryAll(document, selector);
    for (const el of matches) {
      if (this.isElementVisible(el)) return el;
    }
    return null;
  },

  hasVisibleDescendant: function (root, selector) {
    return this.queryAll(root, selector).some((el) =>
      this.isElementVisible(el),
    );
  },

  getVisibleSidebarNavs: function () {
    return this.queryAll(document, '[role="navigation"]').filter((nav) => {
      if (!this.isElementVisible(nav)) return false;
      if (typeof nav.getBoundingClientRect === "function") {
        const rect = nav.getBoundingClientRect();
        return rect.left < 80 && rect.top < 100 && rect.height > 80;
      }
      return true;
    });
  },

  isInboxActive: function () {
    const firstTab = this.findVisibleElement('[role="tablist"] [role="tab"]');
    return firstTab?.getAttribute("aria-selected") === "true";
  },

  hasUnsentDraft: function () {
    const composers = this.queryAll(
      document,
      '[role="main"] [role="textbox"][contenteditable="true"], [role="main"] textarea',
    );
    for (const el of composers) {
      if (!this.isElementVisible(el)) continue;
      const isTextarea = el.tagName?.toUpperCase() === "TEXTAREA";
      const raw = isTextarea ? el.value : el.textContent;
      if (typeof raw === "string" && raw.trim().length > 0) {
        return true;
      }
    }
    return false;
  },

  getSnippetElement: function (anchor) {
    return (
      anchor.querySelector("div.xi81zsa span") ||
      anchor.querySelectorAll("span.xlyipyv")[1] ||
      null
    );
  },

  isOpaqueCSSColor: function (color) {
    if (typeof color !== "string") return false;
    const match = color
      .trim()
      .toLowerCase()
      .match(
        /^rgba?\(\s*([\d.]+[\s,]+[\d.]+[\s,]+[\d.]+)(?:\s*[,/]\s*([\d.]+%?))?\s*\)$/,
      );
    if (!match) return false;
    if (!match[2]) return true;
    const alpha = match[2].endsWith("%")
      ? Number(match[2].slice(0, -1)) / 100
      : Number(match[2]);
    return Number.isFinite(alpha) && alpha >= 0.99 && alpha <= 1.0;
  },

  getOpaqueBackgroundForElement: function (element) {
    if (!element || typeof getComputedStyle !== "function") return null;
    let current = element;
    while (current) {
      const color = getComputedStyle(current)?.backgroundColor;
      if (this.isOpaqueCSSColor(color)) return color.trim();
      current = current.parentElement || null;
    }
    return null;
  },

  getSurfaceBackgroundColor: function () {
    const candidates = [
      this.findVisibleElement('[role="navigation"] header'),
      this.findVisibleElement('[role="navigation"] [role="grid"]'),
      this.findVisibleElement('[role="navigation"]'),
      this.findVisibleElement('[role="main"]'),
      document.body,
      document.documentElement,
    ];
    for (const element of candidates) {
      const color = this.getOpaqueBackgroundForElement(element);
      if (color) return color;
    }
    return null;
  },

  syncTheme: function () {
    const backgroundColor = this.getSurfaceBackgroundColor();
    if (!backgroundColor || backgroundColor === this.lastThemeColor) return;
    this.lastThemeColor = backgroundColor;
    this.postToNative({ type: "theme", backgroundColor });
  },

  observeTheme: function () {
    this.syncTheme();

    const observer = new MutationObserver(() => this.syncTheme());
    const targets = [document.documentElement, document.body].filter(Boolean);
    for (const target of targets) {
      observer.observe(target, {
        attributes: true,
        attributeFilter: ["class", "style"],
      });
    }

    let mediaQuery = null;
    const onMediaChange = () => this.syncTheme();
    if (typeof window.matchMedia === "function") {
      mediaQuery = window.matchMedia("(prefers-color-scheme: dark)");
      if (mediaQuery && typeof mediaQuery.addEventListener === "function") {
        mediaQuery.addEventListener("change", onMediaChange);
      }
    }

    return {
      disconnect: () => {
        observer.disconnect();
        if (
          mediaQuery &&
          typeof mediaQuery.removeEventListener === "function"
        ) {
          mediaQuery.removeEventListener("change", onMediaChange);
        }
      },
    };
  },

  isDescendantOrSelf: function (ancestor, node) {
    if (!ancestor || !node) return false;
    if (ancestor === node) return true;
    if (typeof ancestor.contains === "function") {
      return ancestor.contains(node);
    }
    let current = node.parentElement || null;
    while (current) {
      if (current === ancestor) return true;
      current = current.parentElement || null;
    }
    return false;
  },

  isBoundedHeaderRow: function (element) {
    if (!element) return false;
    if (
      this.hasVisibleDescendant(element, '[role="grid"]') ||
      this.hasVisibleDescendant(element, 'input[type="search"]') ||
      this.hasVisibleDescendant(element, '[role="tablist"]')
    ) {
      return false;
    }
    if (typeof element.getBoundingClientRect === "function") {
      if (element.getBoundingClientRect().height > 90) return false;
    }
    return true;
  },

  getUnshiftedLeft: function (element) {
    if (!element || typeof element.getBoundingClientRect !== "function") {
      return Infinity;
    }
    let left = element.getBoundingClientRect().left;
    if (
      document.documentElement?.classList?.contains?.("goofy-fullscreen") ||
      typeof getComputedStyle !== "function"
    ) {
      return left;
    }
    if (element.getAttribute?.("data-goofy-lightbox-control") === "true") {
      const marginLeft = parseFloat(getComputedStyle(element)?.marginLeft);
      if (Number.isFinite(marginLeft) && marginLeft > 0) {
        left -= marginLeft;
      }
      return left;
    }
    const position = getComputedStyle(element)?.position || "";
    if (position === "fixed" || position === "absolute") {
      return left;
    }
    let current = element;
    while (current) {
      if (current.getAttribute?.("data-goofy-header") === "true") {
        const paddingLeft = parseFloat(getComputedStyle(current)?.paddingLeft);
        if (Number.isFinite(paddingLeft) && paddingLeft > 0) {
          left -= paddingLeft;
        }
        break;
      }
      current = current.parentElement || null;
    }
    return left;
  },

  getVisibleTopLeftMains: function () {
    return this.queryAll(document, '[role="main"]').filter((main) => {
      if (!this.isElementVisible(main)) return false;
      if (typeof main.getBoundingClientRect === "function") {
        const rect = main.getBoundingClientRect();
        return rect.left < 40 && rect.top < 60;
      }
      return true;
    });
  },

  getVisibleTopLeftDialogs: function () {
    return this.queryAll(document, '[role="dialog"]').filter((dialog) => {
      if (!this.isElementVisible(dialog)) return false;
      if (typeof dialog.getBoundingClientRect !== "function") return false;
      const rect = dialog.getBoundingClientRect();
      return (
        rect.left < 40 &&
        rect.top < 40 &&
        rect.width > 200 &&
        rect.height > 200
      );
    });
  },

  getTrafficLightsBounds: function () {
    const raw =
      document.documentElement?.style?.getPropertyValue?.(
        "--goofy-traffic-lights-inset",
      ) ||
      (typeof getComputedStyle === "function" && document.documentElement
        ? getComputedStyle(document.documentElement)?.getPropertyValue?.(
            "--goofy-traffic-lights-inset",
          )
        : "");
    const parsed = parseFloat(raw);
    const inset = Number.isFinite(parsed) && parsed > 0 ? parsed : 38;
    return {
      inset,
      maxLeft: Math.max(0, inset - 2),
      maxTop: Math.ceil(inset * (52 / 38)),
    };
  },

  isRectInTrafficLightsZone: function (rect, limitLeft, maxTop) {
    if (!rect) return false;
    const bottom =
      typeof rect.bottom === "number"
        ? rect.bottom
        : rect.top + (rect.height || 0);
    return bottom > 0 && rect.top < maxTop && rect.left < limitLeft;
  },

  syncMarkerAttribute: function (attribute, targets, previous) {
    const existing = new Set([
      ...this.queryAll(document, `[${attribute}="true"]`),
      ...(previous || []),
    ]);
    for (const el of existing) {
      if (!targets.has(el)) {
        el.removeAttribute?.(attribute);
      }
    }
    for (const target of targets) {
      target.setAttribute?.(attribute, "true");
    }
    return targets;
  },

  markSidebarHeader: function () {
    const { inset, maxLeft, maxTop } = this.getTrafficLightsBounds();
    const navs = this.getVisibleSidebarNavs();
    const targets = new Set();

    for (const nav of navs) {
      let target = null;

      const headers = this.queryAll(nav, "header").filter((el) => {
        if (!this.isElementVisible(el)) return false;
        if (typeof el.getBoundingClientRect === "function") {
          return el.getBoundingClientRect().top < 60;
        }
        return true;
      });
      if (headers.length > 0) {
        target = headers[0];
      }

      if (!target) {
        const headings =
          typeof nav.querySelectorAll === "function"
            ? this.queryAll(nav, 'h1, h2, [role="heading"]')
            : this.queryAll(nav, "h1");
        const visibleHeadings = headings.filter((el) => {
          if (!this.isElementVisible(el)) return false;
          if (typeof el.getBoundingClientRect === "function") {
            return el.getBoundingClientRect().top < 60;
          }
          return true;
        });
        const heading = visibleHeadings[0] || null;
        if (heading) {
          let candidate = heading.parentElement || null;
          let best = null;
          while (candidate && candidate !== nav) {
            if (!this.isBoundedHeaderRow(candidate)) {
              break;
            }
            best = candidate;
            candidate = candidate.parentElement || null;
          }
          target = best || heading;
        }
      }

      if (!target && typeof nav.querySelectorAll === "function") {
        const divs = this.queryAll(nav, "div").filter((el) => {
          if (!this.isElementVisible(el)) return false;
          if (typeof el.getBoundingClientRect !== "function") return false;
          const rect = el.getBoundingClientRect();
          if (
            !(
              rect.top < 30 &&
              rect.height >= 28 &&
              rect.height <= 90 &&
              rect.left < 40
            )
          ) {
            return false;
          }
          return !this.hasVisibleDescendant(el, '[role="grid"]');
        });
        target = divs[0] || null;
      }

      let navTargets = target ? [target] : [];
      const topLeftControls = this.queryAll(
        nav,
        this.TOP_LEFT_CONTROL_SELECTOR,
      ).filter((el) => {
        if (!this.isElementVisible(el)) return false;
        if (el.closest?.('[role="grid"], [role="tablist"]')) return false;
        if (typeof el.getBoundingClientRect !== "function") return false;
        const position =
          typeof getComputedStyle === "function"
            ? getComputedStyle(el)?.position || ""
            : "";
        if (position === "fixed" || position === "absolute") return false;
        const rect = el.getBoundingClientRect();
        return this.isRectInTrafficLightsZone(
          {
            left: this.getUnshiftedLeft(el),
            top: rect.top,
            height: rect.height,
            bottom: rect.bottom,
          },
          maxLeft,
          maxTop,
        );
      });

      for (const control of topLeftControls) {
        if (navTargets.some((t) => this.isDescendantOrSelf(t, control))) {
          continue;
        }
        let commonRow = null;
        if (target) {
          let candidate = target.parentElement || null;
          while (candidate && candidate !== nav) {
            if (!this.isBoundedHeaderRow(candidate)) {
              break;
            }
            if (this.isDescendantOrSelf(candidate, control)) {
              commonRow = candidate;
              break;
            }
            candidate = candidate.parentElement || null;
          }
        }
        if (commonRow) {
          navTargets = navTargets.filter(
            (t) => !this.isDescendantOrSelf(commonRow, t),
          );
          target = commonRow;
          navTargets.push(commonRow);
        } else {
          let candidate = control.parentElement || null;
          let best = null;
          while (candidate && candidate !== nav) {
            if (!this.isBoundedHeaderRow(candidate)) {
              break;
            }
            best = candidate;
            candidate = candidate.parentElement || null;
          }
          const controlRow = best || control;
          if (!navTargets.some((t) => this.isDescendantOrSelf(t, controlRow))) {
            navTargets = navTargets.filter(
              (t) => !this.isDescendantOrSelf(controlRow, t),
            );
            navTargets.push(controlRow);
          }
        }
      }

      for (const navTarget of navTargets) {
        targets.add(navTarget);
      }
    }

    if (navs.length === 0) {
      for (const main of this.getVisibleTopLeftMains()) {
        let mainTarget = null;
        const headers = this.queryAll(main, "header").filter((el) => {
          if (!this.isElementVisible(el)) return false;
          if (typeof el.getBoundingClientRect === "function") {
            const rect = el.getBoundingClientRect();
            return rect.top < 60 && rect.left < 40;
          }
          return true;
        });
        if (headers.length > 0) {
          mainTarget = headers[0];
        }
        if (!mainTarget && typeof main.querySelectorAll === "function") {
          const divs = this.queryAll(main, "div").filter((el) => {
            if (!this.isElementVisible(el)) return false;
            if (typeof el.getBoundingClientRect !== "function") return false;
            const rect = el.getBoundingClientRect();
            if (
              !(
                rect.top < 30 &&
                rect.height >= 28 &&
                rect.height <= 90 &&
                rect.left < 40
              )
            ) {
              return false;
            }
            return !this.hasVisibleDescendant(el, '[role="grid"]');
          });
          mainTarget = divs[0] || null;
        }
        if (mainTarget) targets.add(mainTarget);
      }
    }

    const addOutermostControl = (set, control) => {
      if (
        Array.from(set).some((t) => this.isDescendantOrSelf(t, control))
      ) {
        return;
      }
      for (const existing of Array.from(set)) {
        if (this.isDescendantOrSelf(control, existing)) {
          set.delete(existing);
        }
      }
      set.add(control);
    };

    const dialogLightboxTargets = new Set();
    for (const dialog of this.getVisibleTopLeftDialogs()) {
      const dialogControls = this.queryAll(
        dialog,
        this.TOP_LEFT_CONTROL_SELECTOR,
      ).filter((el) => {
        if (!this.isElementVisible(el)) return false;
        if (typeof el.getBoundingClientRect !== "function") return false;
        const rect = el.getBoundingClientRect();
        return this.isRectInTrafficLightsZone(
          {
            left: this.getUnshiftedLeft(el),
            top: rect.top,
            height: rect.height,
            bottom: rect.bottom,
          },
          inset,
          maxTop,
        );
      });

      for (const control of dialogControls) {
        const position =
          typeof getComputedStyle === "function"
            ? getComputedStyle(control)?.position || ""
            : "";
        const isOutOfFlow = position === "fixed" || position === "absolute";
        if (!isOutOfFlow) {
          let candidate = control.parentElement || null;
          let topBar = null;
          while (candidate && candidate !== dialog) {
            if (typeof candidate.getBoundingClientRect === "function") {
              const rect = candidate.getBoundingClientRect();
              if (
                rect.top < 30 &&
                rect.height >= 28 &&
                rect.height <= 90 &&
                rect.left < 40 &&
                rect.width >= 200
              ) {
                topBar = candidate;
              }
            }
            candidate = candidate.parentElement || null;
          }
          if (topBar) {
            targets.add(topBar);
            continue;
          }
        }
        addOutermostControl(dialogLightboxTargets, control);
      }
    }

    this.lastMarkedHeaders = this.syncMarkerAttribute(
      "data-goofy-header",
      targets,
      this.lastMarkedHeaders,
    );

    const lightboxTargets = new Set(dialogLightboxTargets);
    const isFullScreen = Boolean(
      document.documentElement?.classList?.contains?.("goofy-fullscreen"),
    );

    if (!isFullScreen) {
      const prevLightbox = new Set([
        ...this.queryAll(document, '[data-goofy-lightbox-control="true"]'),
        ...(this.lastMarkedLightboxControls || []),
      ]);
      for (const el of prevLightbox) {
        if (!dialogLightboxTargets.has(el)) {
          el.removeAttribute?.("data-goofy-lightbox-control");
        }
      }

      const fallbackContainers =
        navs.length > 0 ? navs : this.getVisibleTopLeftMains();
      for (const container of fallbackContainers) {
        const controls = this.queryAll(
          container,
          this.TOP_LEFT_CONTROL_SELECTOR,
        );
        for (const control of controls) {
          if (!this.isElementVisible(control)) continue;
          if (
            control.closest?.(
              '[role="grid"], [role="tablist"], [role="dialog"]',
            )
          ) {
            continue;
          }
          if (targets.has(control)) continue;
          if (typeof control.getBoundingClientRect !== "function") continue;
          const rect = control.getBoundingClientRect();
          if (!this.isRectInTrafficLightsZone(rect, maxLeft, maxTop)) continue;

          // If inside a marked header whose CSS padding hasn't applied (e.g. unit test mock
          // with no CSS engine), skip so in-flow controls aren't double-marked.
          const markedAncestor = Array.from(targets).find((t) =>
            this.isDescendantOrSelf(t, control),
          );
          if (markedAncestor) {
            if (typeof getComputedStyle !== "function") continue;
            const padLeft = parseFloat(
              getComputedStyle(markedAncestor)?.paddingLeft,
            );
            if (!(Number.isFinite(padLeft) && padLeft > 0)) continue;
          }

          addOutermostControl(lightboxTargets, control);
        }
      }
    }

    this.lastMarkedLightboxControls = this.syncMarkerAttribute(
      "data-goofy-lightbox-control",
      lightboxTargets,
      this.lastMarkedLightboxControls,
    );

    return Array.from(new Set([...targets, ...lightboxTargets]));
  },

  observeSidebarHeader: function () {
    let lastHref = window.location?.href || "";
    let lastHasNav = this.getVisibleSidebarNavs().length > 0;
    let lastHasMain = this.getVisibleTopLeftMains().length > 0;
    let lastMarked = this.markSidebarHeader();
    let earlyTimer = null;
    const trailingTimers = new Set();
    let resizeTimer = null;

    const getUncoveredTopLeftMap = () => {
      const uncovered = new Map();
      if (document.documentElement?.classList?.contains?.("goofy-fullscreen")) {
        return uncovered;
      }
      const { inset, maxLeft, maxTop } = this.getTrafficLightsBounds();
      const recordIfInZone = (el, limitLeft) => {
        if (
          !this.isElementVisible(el) ||
          typeof el.getBoundingClientRect !== "function"
        ) {
          return;
        }
        const rect = el.getBoundingClientRect();
        if (this.isRectInTrafficLightsZone(rect, limitLeft, maxTop)) {
          uncovered.set(el, `${Math.round(rect.left)},${Math.round(rect.top)}`);
        }
      };
      const navs = this.getVisibleSidebarNavs();
      const containers = navs.length > 0 ? navs : this.getVisibleTopLeftMains();
      for (const container of containers) {
        const headings = this.queryAll(container, 'h1, h2, [role="heading"]');
        for (const heading of headings) {
          recordIfInZone(heading, maxLeft);
        }
        const controls = this.queryAll(
          container,
          this.TOP_LEFT_CONTROL_SELECTOR,
        );
        for (const control of controls) {
          if (control.closest?.('[role="grid"], [role="tablist"]')) continue;
          recordIfInZone(control, maxLeft);
        }
      }
      for (const dialog of this.getVisibleTopLeftDialogs()) {
        const controls = this.queryAll(dialog, this.TOP_LEFT_CONTROL_SELECTOR);
        for (const control of controls) {
          recordIfInZone(control, inset);
        }
      }
      return uncovered;
    };

    let lastUncovered = getUncoveredTopLeftMap();

    const clearBurstTimers = () => {
      if (earlyTimer !== null) {
        clearTimeout(earlyTimer);
        earlyTimer = null;
      }
      for (const id of trailingTimers) {
        clearTimeout(id);
      }
      trailingTimers.clear();
    };

    const refresh = () => {
      lastHref = window.location?.href || "";
      lastHasNav = this.getVisibleSidebarNavs().length > 0;
      lastHasMain = this.getVisibleTopLeftMains().length > 0;
      lastMarked = this.markSidebarHeader();
      lastUncovered = getUncoveredTopLeftMap();
    };

    const scheduleRefreshBurst = () => {
      if (earlyTimer === null) {
        earlyTimer = setTimeout(() => {
          earlyTimer = null;
          refresh();
        }, 50);
      }
      for (const id of trailingTimers) {
        clearTimeout(id);
      }
      trailingTimers.clear();
      for (const delay of [250, 600]) {
        const id = setTimeout(() => {
          trailingTimers.delete(id);
          refresh();
        }, delay);
        trailingTimers.add(id);
      }
    };

    let clickHandler = null;
    let visibilityHandler = null;
    if (typeof document.addEventListener === "function") {
      clickHandler = (event) => {
        if (
          event?.target?.closest?.(
            '[role="navigation"], [role="main"], [role="dialog"]',
          )
        ) {
          scheduleRefreshBurst();
        }
      };
      document.addEventListener("click", clickHandler, true);
      visibilityHandler = () => {
        if (!document.hidden) refresh();
      };
      document.addEventListener("visibilitychange", visibilityHandler, false);
    }

    const onHistoryChange = () => {
      refresh();
      scheduleRefreshBurst();
    };
    const onResize = () => {
      if (resizeTimer !== null) clearTimeout(resizeTimer);
      resizeTimer = setTimeout(() => {
        resizeTimer = null;
        refresh();
      }, 100);
    };
    if (typeof window.addEventListener === "function") {
      window.addEventListener("popstate", onHistoryChange, false);
      window.addEventListener("hashchange", onHistoryChange, false);
      window.addEventListener("resize", onResize, false);
    }

    const hasNewUncoveredTopLeftElement = () => {
      const currentUncovered = getUncoveredTopLeftMap();
      for (const [el, pos] of currentUncovered) {
        if (lastUncovered.get(el) !== pos) return true;
      }
      return false;
    };

    const healthTimer = setInterval(() => {
      if (document.hidden) return;
      const currentHref = window.location?.href || "";
      const currentHasNav = this.getVisibleSidebarNavs().length > 0;
      const currentHasMain = this.getVisibleTopLeftMains().length > 0;
      const markedStale = lastMarked.some(
        (el) => !document.contains(el) || !this.isElementVisible(el),
      );
      if (
        currentHref !== lastHref ||
        currentHasNav !== lastHasNav ||
        currentHasMain !== lastHasMain ||
        markedStale ||
        hasNewUncoveredTopLeftElement()
      ) {
        refresh();
      }
    }, 500);

    return {
      disconnect: () => {
        clearInterval(healthTimer);
        if (resizeTimer !== null) {
          clearTimeout(resizeTimer);
          resizeTimer = null;
        }
        clearBurstTimers();
        if (
          clickHandler &&
          typeof document.removeEventListener === "function"
        ) {
          document.removeEventListener("click", clickHandler, true);
        }
        if (
          visibilityHandler &&
          typeof document.removeEventListener === "function"
        ) {
          document.removeEventListener(
            "visibilitychange",
            visibilityHandler,
            false,
          );
        }
        if (typeof window.removeEventListener === "function") {
          window.removeEventListener("popstate", onHistoryChange, false);
          window.removeEventListener("hashchange", onHistoryChange, false);
          window.removeEventListener("resize", onResize, false);
        }
      },
    };
  },

  hasDirectVisibleText: function (element) {
    if (!element || !element.childNodes) return false;
    for (const node of element.childNodes) {
      if (
        node.nodeType === Node.TEXT_NODE &&
        typeof node.textContent === "string" &&
        node.textContent.trim().length > 0
      ) {
        return true;
      }
    }
    return false;
  },

  isNearScrollbar: function (element, clientX, clientY) {
    if (
      !element ||
      typeof clientX !== "number" ||
      typeof clientY !== "number"
    ) {
      return false;
    }
    let current = element;
    let depth = 0;
    while (current && depth < 8) {
      const canScrollY =
        typeof current.scrollHeight === "number" &&
        typeof current.clientHeight === "number" &&
        current.scrollHeight > current.clientHeight;
      const canScrollX =
        typeof current.scrollWidth === "number" &&
        typeof current.clientWidth === "number" &&
        current.scrollWidth > current.clientWidth;

      if (
        (canScrollY || canScrollX) &&
        typeof current.getBoundingClientRect === "function"
      ) {
        const rect = current.getBoundingClientRect();
        const style =
          typeof getComputedStyle === "function"
            ? getComputedStyle(current)
            : null;
        const overflowY = style?.overflowY || "";
        const overflowX = style?.overflowX || "";

        if (canScrollY) {
          if (clientX >= rect.left + current.clientWidth) return true;
          if (
            (overflowY === "auto" || overflowY === "scroll") &&
            clientX >= rect.right - 14
          ) {
            return true;
          }
        }
        if (canScrollX) {
          if (clientY >= rect.top + current.clientHeight) return true;
          if (
            (overflowX === "auto" || overflowX === "scroll") &&
            clientY >= rect.bottom - 14
          ) {
            return true;
          }
        }
      }

      current = current.parentElement || null;
      depth += 1;
    }
    return false;
  },

  isDraggableDeadSpace: function (event) {
    if (!event) return false;
    if (event.button !== 0) return false;
    if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) {
      return false;
    }
    if (event.defaultPrevented) return false;

    const rawTarget = event.target;
    const element =
      rawTarget?.nodeType === Node.TEXT_NODE
        ? rawTarget.parentElement
        : rawTarget;
    if (!element || typeof element.closest !== "function") return false;
    if (element.closest(this.INTERACTIVE_DRAG_EXCLUDE_SELECTOR)) return false;

    const hasText = this.hasDirectVisibleText(element);
    const textContainer = element.closest('[dir="auto"]');
    const hasContainerText =
      Boolean(textContainer) &&
      typeof textContainer.textContent === "string" &&
      textContainer.textContent.trim().length > 0;
    if (typeof getComputedStyle === "function") {
      const style = getComputedStyle(element);
      const cursor = (style?.cursor || "").toLowerCase();
      if (this.NON_DRAG_CURSORS.has(cursor)) return false;
      const userSelect = (
        style?.userSelect ||
        style?.webkitUserSelect ||
        ""
      ).toLowerCase();
      if (hasText && userSelect !== "none") return false;
      if (hasContainerText) {
        const containerStyle = getComputedStyle(textContainer);
        const containerSelect = (
          containerStyle?.userSelect ||
          containerStyle?.webkitUserSelect ||
          ""
        ).toLowerCase();
        if (containerSelect !== "none") return false;
      }
    } else if (hasText || hasContainerText) {
      return false;
    }

    if (this.isNearScrollbar(element, event.clientX, event.clientY)) {
      return false;
    }

    return true;
  },

  setupWindowDrag: function () {
    if (typeof document.addEventListener !== "function") {
      return { disconnect: () => {} };
    }

    let pendingDrag = null;
    let dragListenersAttached = false;

    const detachDragListeners = () => {
      if (!dragListenersAttached) return;
      dragListenersAttached = false;
      if (typeof document.removeEventListener === "function") {
        document.removeEventListener("mousemove", onMouseMove, false);
        document.removeEventListener("mouseup", onMouseUp, false);
      }
      if (typeof window.removeEventListener === "function") {
        window.removeEventListener("blur", onBlur, false);
      }
    };

    const attachDragListeners = () => {
      if (dragListenersAttached) return;
      dragListenersAttached = true;
      document.addEventListener("mousemove", onMouseMove, false);
      document.addEventListener("mouseup", onMouseUp, false);
      if (typeof window.addEventListener === "function") {
        window.addEventListener("blur", onBlur, false);
      }
    };

    const onMouseDown = (event) => {
      detachDragListeners();
      pendingDrag = null;
      if (this.isDraggableDeadSpace(event)) {
        pendingDrag = {
          startX: event.clientX ?? 0,
          startY: event.clientY ?? 0,
        };
        attachDragListeners();
      }
    };

    const onMouseMove = (event) => {
      if (!pendingDrag) {
        detachDragListeners();
        return;
      }
      if (typeof event.buttons === "number" && (event.buttons & 1) === 0) {
        pendingDrag = null;
        detachDragListeners();
        return;
      }
      const dx = (event.clientX ?? 0) - pendingDrag.startX;
      const dy = (event.clientY ?? 0) - pendingDrag.startY;
      if (dx * dx + dy * dy >= 16) {
        pendingDrag = null;
        detachDragListeners();
        window.getSelection?.()?.removeAllRanges?.();
        this.postToNative({ type: "startWindowDrag" });
      }
    };

    const onMouseUp = () => {
      pendingDrag = null;
      detachDragListeners();
    };

    const onBlur = () => {
      pendingDrag = null;
      detachDragListeners();
    };

    const onDblClick = (event) => {
      if (
        typeof event.clientY === "number" &&
        event.clientY <= 56 &&
        this.isDraggableDeadSpace(event)
      ) {
        this.postToNative({ type: "toggleWindowZoom" });
      }
    };

    document.addEventListener("mousedown", onMouseDown, false);
    document.addEventListener("dblclick", onDblClick, false);

    return {
      disconnect: () => {
        pendingDrag = null;
        detachDragListeners();
        if (typeof document.removeEventListener === "function") {
          document.removeEventListener("mousedown", onMouseDown, false);
          document.removeEventListener("dblclick", onDblClick, false);
        }
      },
    };
  },

  reportHealth: function (stage) {
    const firstTab = document.querySelector('[role="tablist"] [role="tab"]');
    const rows = Array.from(
      document.querySelectorAll('[role="navigation"] [role="row"] a'),
    );
    const withHref = rows.filter((a) => Boolean(a.getAttribute("href"))).length;
    const withTitle = rows.filter((a) =>
      Boolean(a.querySelector("span.xlyipyv")?.textContent),
    ).length;
    const withSnippet = rows.filter((a) =>
      Boolean(this.getSnippetElement(a)),
    ).length;
    const unread = document.querySelectorAll(
      '[role="navigation"] [role="row"] [role="button"] .x1spa7qu',
    ).length;
    const muted = rows.filter((a) =>
      Boolean(a.querySelector("svg.x14rh7hd")),
    ).length;
    const banner = document.querySelector('[role="banner"]');
    const bannerHidden =
      banner && typeof getComputedStyle === "function"
        ? getComputedStyle(banner).display === "none"
        : null;
    const hasNewButton = Boolean(
      document.querySelector('a[href="/messages/new/"]'),
    );
    const hasSearchInput = Boolean(
      document.querySelector('[role="navigation"] input[type="search"]'),
    );
    let geometrySuffix = "";
    const headerEl =
      this.findVisibleElement('[data-goofy-header="true"]') ||
      this.findVisibleElement('[role="navigation"] header');
    const h1El =
      this.findVisibleElement('[role="navigation"] h1') ||
      this.findVisibleElement('[role="navigation"] h2') ||
      this.findVisibleElement('[role="navigation"] [role="heading"]');
    if (
      (headerEl && typeof headerEl.getBoundingClientRect === "function") ||
      (h1El && typeof h1El.getBoundingClientRect === "function")
    ) {
      const formatRect = (el) => {
        if (!el || typeof el.getBoundingClientRect !== "function") return "none";
        const r = el.getBoundingClientRect();
        const padL =
          typeof getComputedStyle === "function"
            ? getComputedStyle(el).paddingLeft || ""
            : "";
        return `${el.tagName || "EL"}@${Math.round(r.x)},${Math.round(r.y)},${Math.round(r.width)},${Math.round(r.height)}${padL ? `(padL=${padL})` : ""}`;
      };
      geometrySuffix = ` header=${formatRect(headerEl)} h1=${formatRect(h1El)}`;
    }
    this.log(
      `Health(${stage}): tablist=${Boolean(firstTab)} inboxActive=${this.isInboxActive()} rows=${rows.length} hrefs=${withHref} titles=${withTitle} snippets=${withSnippet} unread=${unread} muted=${muted} bannerHidden=${bannerHidden} newBtn=${hasNewButton} search=${hasSearchInput} theme=${this.lastThemeColor || "none"}${geometrySuffix}`,
    );
  },

  // --- Badge count ---

  getThreadAnchors: function (gridElement = null) {
    const scope =
      gridElement ||
      this.findVisibleElement('[role="navigation"] [role="grid"]');
    if (scope && typeof scope.querySelectorAll === "function") {
      return Array.from(scope.querySelectorAll('[role="row"] a'));
    }
    return Array.from(
      document.querySelectorAll('[role="navigation"] [role="row"] a'),
    );
  },

  updateBadgeCount: function (gridElement = null, knownUnreadCount = null) {
    if (!this.isInboxActive()) return;

    let count;
    if (typeof knownUnreadCount === "number") {
      count = knownUnreadCount;
    } else {
      const scope =
        gridElement ||
        this.findVisibleElement('[role="navigation"] [role="grid"]');
      if (scope && typeof scope.querySelectorAll === "function") {
        count = scope.querySelectorAll(
          '[role="row"] [role="button"] .x1spa7qu',
        ).length;
      } else {
        count = document.querySelectorAll(
          '[role="navigation"] [role="row"] [role="button"] .x1spa7qu',
        ).length;
      }
    }
    if (count === this.lastBadgeCount) return;
    this.lastBadgeCount = count;
    this.postToNative({ type: "badge", count });
    this.log(`Badge count: ${count}`);
  },

  // --- New message detection ---

  checkForNewMessages: function (gridElement = null) {
    if (!this.isInboxActive()) return null;

    const threads = this.getThreadAnchors(gridElement)
      .map((a, index) => ({
        threadKey: a.getAttribute("href"),
        threadName: a.querySelector("span.xlyipyv")?.textContent || "",
        snippet: this.getTextWithImageAlts(this.getSnippetElement(a)),
        isUnread: !!a.querySelector('[role="button"] .x1spa7qu'),
        isMuted: !!a.querySelector('svg.x14rh7hd'),
        position: index,
      }))
      .filter((t) => Boolean(t.threadKey));

    let unreadCount = 0;
    for (const thread of threads) {
      if (thread.isUnread) unreadCount += 1;
    }

    let firstRun = false;
    if (threads.length > 0 && this.threadSnapshots == null) {
      this.threadSnapshots = new Map();
      firstRun = true;
      if (!this.hasReportedThreadsHealth) {
        this.hasReportedThreadsHealth = true;
        this.reportHealth("firstRun");
      }
    }

    threads.forEach((thread) => {
      const prev = this.threadSnapshots.get(thread.threadKey);
      const snapshot =
        prev && thread.snippet === "" && prev.snippet !== ""
          ? { ...thread, snippet: prev.snippet }
          : thread;
      this.threadSnapshots.set(thread.threadKey, snapshot);

      if (!thread.isUnread) return;
      if (thread.isMuted) return;

      let shouldNotify = false;

      if (prev) {
        if (!prev.isUnread) {
          shouldNotify = true;
        } else if (
          prev.snippet !== "" &&
          thread.snippet !== "" &&
          thread.snippet !== prev.snippet
        ) {
          shouldNotify = true;
        }
      } else {
        if (thread.position === 0 && !firstRun) {
          shouldNotify = true;
        }
      }

      if (shouldNotify) {
        const hasIgnoredPrefix = this.IGNORED_SNIPPET_PREFIXES.some(
          (prefix) => thread.snippet.startsWith(prefix),
        );
        if (hasIgnoredPrefix) return;

        this.postToNative({
          type: "notification",
          title: thread.threadName,
          body: thread.snippet,
          threadKey: thread.threadKey,
        });
      }
    });

    if (
      this.threadSnapshots &&
      this.threadSnapshots.size > this.MAX_THREAD_SNAPSHOTS
    ) {
      const currentKeys = new Set(threads.map((t) => t.threadKey));
      for (const key of this.threadSnapshots.keys()) {
        if (this.threadSnapshots.size <= this.MAX_THREAD_SNAPSHOTS) break;
        if (!currentKeys.has(key)) {
          this.threadSnapshots.delete(key);
        }
      }
    }

    return unreadCount;
  },

  // --- Actions called from Swift ---

  navigateToThread: function (threadKey) {
    if (typeof threadKey !== "string" || threadKey.length === 0) return;

    let parsed;
    try {
      parsed = new URL(threadKey, window.location.origin);
    } catch {
      return;
    }
    if (
      parsed.origin !== window.location.origin ||
      !parsed.pathname.startsWith("/messages/")
    ) {
      return;
    }

    const links = Array.from(document.querySelectorAll("a[href]")).filter(
      (a) => a.getAttribute("href") === threadKey,
    );
    const link = links.find((a) => this.isElementVisible(a)) || links[0];
    if (link) {
      link.click();
    } else {
      window.location.href = parsed.href;
    }
  },

  newMessage: function () {
    const link =
      this.findVisibleElement('a[href="/messages/new/"]') ||
      document.querySelector('a[href="/messages/new/"]');
    if (link) {
      link.click();
    } else {
      window.location.href = "/messages/new/";
    }
  },

  focusSearch: function () {
    const input = this.findVisibleElement(
      '[role="navigation"] input[type="search"]',
    );
    if (input) {
      input.click();
      input.focus();
    }
  },

  // --- Init ---

  init: function () {
    this.log("Initializing Goofy");

    const headerHandle = this.observeSidebarHeader();

    const gridHandle = this.observe('[role="navigation"] [role="grid"]', (element) => {
      const unreadCount = this.checkForNewMessages(element);
      this.updateBadgeCount(element, unreadCount);
    }, {
      characterData: true,
      debounceMs: 200,
      onSetup: (element) => {
        this.markSidebarHeader();
        const unreadCount = this.checkForNewMessages(element);
        this.updateBadgeCount(element, unreadCount);
        this.syncTheme();
        this.reportHealth("setup");
      },
      onRemove: () => {
        this.threadSnapshots = null;
        this.lastBadgeCount = null;
        this.hasReportedThreadsHealth = false;
      },
    });

    const themeHandle = this.observeTheme();
    const dragHandle = this.setupWindowDrag();

    return {
      disconnect: () => {
        gridHandle.disconnect();
        themeHandle.disconnect();
        headerHandle.disconnect();
        dragHandle.disconnect();
      },
    };
  },
};

if (!window.__GOOFY_DISABLE_AUTO_INIT) {
  window.__GOOFY.init();
}
