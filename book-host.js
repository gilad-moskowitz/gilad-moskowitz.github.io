// Loads the About-me book when its section comes near the screen; no click
// needed. The book draws the pages written in #about-book.
(function () {
  const source = document.getElementById('about-book');
  const book = document.querySelector('.book');
  if (!source || !book) return;

  const host = book.querySelector('[data-book-host]');
  const frame = book.querySelector('.book-frame');
  const prev = book.querySelector('.book-prev');
  const next = book.querySelector('.book-next');
  const pos = book.querySelector('.book-pos');
  const tabsBox = book.querySelector('.book-tabs');
  const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;

  const about = book.closest('.about-book');
  const title = document.getElementById('about-title');

  // The book starts closed, on its cover.
  book.classList.add('is-closed');

  // The hidden article's links shouldn't take keyboard focus while the book
  // is showing; screen readers still read them.
  const linksFocusable = (on) => source.querySelectorAll('a').forEach((a) => {
    if (on) a.removeAttribute('tabindex'); else a.setAttribute('tabindex', '-1');
  });
  linksFocusable(false);

  // "Read as text": the first stop when tabbing past the heading. It shows
  // only while it has focus, on the heading's line, and swaps the book for
  // the same pages as plain text. While the text shows, it stays in view and
  // reads "Back to the book".
  let textMode = false;
  const modeBtn = document.createElement('button');
  modeBtn.type = 'button';
  modeBtn.className = 'book-mode';
  modeBtn.textContent = 'Read as text';
  const placeMode = () => {
    if (title) about.style.setProperty('--mode-top', title.offsetTop + title.offsetHeight / 2 + 'px');
  };
  const setTextMode = (on) => {
    textMode = on;
    about.classList.toggle('is-text', on);
    modeBtn.textContent = on ? 'Back to the book' : 'Read as text';
    linksFocusable(on);
    placeMode();
    if (!on) setVw();
  };
  modeBtn.addEventListener('focus', placeMode);
  modeBtn.addEventListener('click', () => setTextMode(!textMode));
  if (about && title) title.after(modeBtn);

  // Flutter's drawing area is hidden from screen readers, who read the
  // article instead, so nothing Flutter adds should take keyboard focus
  // either. Flutter makes its view focusable, and adds an "Enable
  // accessibility" button at the end of the page; keep both out of the way.
  const keepOutOfTabOrder = () => {
    host.querySelectorAll('[tabindex]:not([tabindex="-1"])').forEach((el) => el.setAttribute('tabindex', '-1'));
    document.querySelectorAll('body > flt-semantics-placeholder').forEach((el) => {
      if (el.getAttribute('tabindex') !== '-1') el.setAttribute('tabindex', '-1');
      if (!el.hasAttribute('aria-hidden')) el.setAttribute('aria-hidden', 'true');
    });
  };
  const watchFlutter = new MutationObserver(keepOutOfTabOrder);
  watchFlutter.observe(host, { subtree: true, childList: true, attributes: true, attributeFilter: ['tabindex'] });
  watchFlutter.observe(document.body, { childList: true });

  // Read the pages out of the article.
  const sections = [...source.children];
  const indexOf = (id) => sections.findIndex((s) => s.id === id);
  const text = (el) => (el ? el.textContent.replace(/\s+/g, ' ').trim() : '');
  let head = '';
  const pages = sections.map((s) => {
    const title = text(s.querySelector('h3'));
    if (s.dataset.chapter || s.dataset.tab) head = title;
    return {
      kind: s.dataset.kind,
      title,
      chapter: s.dataset.chapter || '',
      head,
      src: s.dataset.src || '',
      slot: s.dataset.slot || '',
      aspect: Number(s.dataset.aspect || 1.5),
      caption: text(s.querySelector('figcaption')),
      body: [...s.querySelectorAll(':scope > p:not(.note):not(.fallback)')].map(text),
      note: text(s.querySelector(':scope > p.note')),
      links: [...s.querySelectorAll(':scope > a')].map((a) => ({ label: text(a), href: a.getAttribute('href') })),
      entries: [...s.querySelectorAll(':scope > ol a')].map((a) => ({
        label: text(a), page: indexOf(a.getAttribute('href').slice(1)),
      })),
      items: [...s.querySelectorAll(':scope > dl > dt')].map((dt) => ({
        year: text(dt), text: text(dt.nextElementSibling),
      })),
      papers: [...s.querySelectorAll(':scope > ul > li')].map((li) => ({
        venue: text(li.querySelector('.venue')),
        title: text(li.querySelector('cite')),
        authors: text(li.querySelector('.with')),
        about: text(li.querySelector('p')),
        links: [...li.querySelectorAll('a')].map((a) => ({ label: text(a), href: a.getAttribute('href') })),
      })),
    };
  });
  window.__bookPages = JSON.stringify(pages);

  // A last page of kind "back" is the back cover. When it falls on a
  // left-hand page (odd) it stands alone, and a two-page book closes on it.
  const back = pages.length > 1 && pages[pages.length - 1].kind === 'back' ? pages.length - 1 : -1;
  const backAlone = back > 0 && back % 2 === 1;
  const setClosed = (page) => {
    book.classList.toggle('is-closed', page === 0);
    book.classList.toggle('is-closed-back', backAlone && page === back);
  };

  // Where the book sits in Flutter's drawing area, which is wider and taller
  // than the book: [left, top, width, height] in CSS pixels.
  window.__bookFrame = () => {
    const f = frame.getBoundingClientRect();
    const h = host.getBoundingClientRect();
    return [f.left - h.left, f.top - h.top, f.width, f.height];
  };

  // Flutter's drawing area lies over the page around the book but takes no
  // clicks (pointer-events: none), so the tabs, buttons and headings under it
  // still work. Presses on the book itself land on this grip, which sits
  // inside Flutter's view element: Flutter listens there for presses, moves
  // and releases, so they reach it as they are. The grip holds on to the
  // pointer, so a drag carries on past the book's edge.
  const grip = document.createElement('div');
  grip.className = 'book-grip';
  const placeGrip = () => {
    let [x, y, w, h] = window.__bookFrame();
    // A closed two-page book shows only its cover (or back cover), in the
    // middle: the tabs beside it must stay clickable.
    const closed = book.classList.contains('is-closed') || book.classList.contains('is-closed-back');
    if (w > h && closed) { x += w / 4; w /= 2; }
    Object.assign(grip.style, { left: x + 'px', top: y + 'px', width: w + 'px', height: h + 'px' });
  };
  const attachGrip = () => {
    const view = host.querySelector('flutter-view');
    if (!view) return;
    if (grip.parentNode !== view) view.append(grip);
    placeGrip();
  };
  // The book has nothing to scroll: let the mouse wheel scroll the page.
  grip.addEventListener('wheel', (e) => e.stopPropagation(), { passive: true });
  grip.addEventListener('pointerdown', (e) => {
    interacted = true;
    window.__bookPeekStop?.(); // the reader's own drag wins over the hint
    try { grip.setPointerCapture(e.pointerId); } catch (_) { /* not capturable */ }
  });

  // Keep --vw (the window's width without its scrollbar) current, and tell
  // the book when it may have moved. Watching the root element also catches
  // a scrollbar appearing or going away.
  let relayout = 0;
  const root = document.documentElement;
  const setVw = () => {
    const vw = root.clientWidth + 'px';
    if (root.style.getPropertyValue('--vw') !== vw) root.style.setProperty('--vw', vw);
    cancelAnimationFrame(relayout);
    relayout = requestAnimationFrame(() => {
      if (grip.isConnected) attachGrip();
      window.__bookRelayout?.();
      if (modeBtn.isConnected) placeMode();
    });
  };
  setVw();
  new ResizeObserver(setVw).observe(root);

  // Chapter tabs on the book's edge.
  // On narrow screens the tabs share the page's edge in proportion to the
  // length of each label's longest line (a label may break onto two lines),
  // and the labels' font is sized so they all fit (see book.css).
  const measure = (() => {
    const c = document.createElement('canvas').getContext('2d');
    return (t) => { c.font = '100px Literata, Georgia, serif'; return c.measureText(t).width / 100; };
  })();
  const longestLine = (label) => {
    const words = label.split(' ');
    let best = measure(label);
    for (let i = 1; i < words.length; i++) {
      best = Math.min(best, Math.max(measure(words.slice(0, i).join(' ')), measure(words.slice(i).join(' '))));
    }
    return best;
  };
  const sizeTabs = () => {
    let total = 0;
    tabs.forEach((b) => {
      const em = longestLine(b.textContent);
      total += em;
      b.style.setProperty('--len', em.toFixed(3));
    });
    tabsBox.style.setProperty('--total-em', total.toFixed(3));
    tabsBox.style.setProperty('--tabs', tabs.length);
  };
  // The first tab goes back to the cover.
  const chapters = [
    { label: 'Cover', page: 0, only: true },
    ...sections.map((s, page) => ({ label: s.dataset.tab, page })).filter((c) => c.label),
  ];
  // A tab chosen before the book has loaded is turned to once it has.
  let pending = null;
  // The tab last pressed; any other way of turning forgets it.
  let chosen = -1;
  const goTo = (page) => {
    interacted = true;
    if (ready) window.__bookGoTo?.(page); else pending = page;
  };
  const tabs = chapters.map((c, i) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = c.label;
    b.addEventListener('click', () => { chosen = i; goTo(c.page); markTab(); });
    tabsBox.append(b);
    return b;
  });
  sizeTabs();
  document.fonts?.load('10px Literata').then(sizeTabs, () => {});

  let interacted = false;
  let ready = false;
  // Someone already pressing or tabbing through the book needs no hint.
  book.addEventListener('pointerdown', () => { interacted = true; });
  book.addEventListener('focusin', () => { interacted = true; });

  window.__bookReady = () => {
    // Wait two frames so the first picture is on screen before fading in.
    requestAnimationFrame(() => requestAnimationFrame(() => {
      attachGrip();
      keepOutOfTabOrder();
      book.dataset.state = 'ready';
      ready = true;
      if (pending !== null) window.__bookGoTo?.(pending);
      pending = null;
      maybePeek();
    }));
  };

  // The page buttons are marked unavailable rather than disabled, so one
  // that runs out of pages keeps the keyboard focus.
  const setAvailable = (button, on) => button.setAttribute('aria-disabled', String(!on));
  const available = (button) => button.getAttribute('aria-disabled') !== 'true';

  window.__bookPageChanged = (page, count, isBook, hasPrev, hasNext) => {
    setAvailable(prev, hasPrev);
    setAvailable(next, hasNext);
    const last = count - 1;
    // The covers carry no page number.
    const numbered = back > 0 ? back - 1 : last;
    // In a book a page is shown with its facing page; left pages are odd.
    const left = isBook ? (page % 2 === 1 ? page : page - 1) : page;
    const right = isBook ? Math.min(left + 1, last) : page;
    pos.textContent = page === 0 ? 'Cover' : left === back ? 'Back cover'
      : left === right ? `Page ${left} of ${numbered}` : `Pages ${left}–${right} of ${numbered}`;
    shown = { page, left, right };
    markTab();
  };

  // Mark the chapter on show: the first one that starts on a visible page
  // or, if none starts here, the one these pages belong to. When two
  // chapters start on one spread, a tab just pressed keeps its mark (the
  // book doesn't turn for it, so the tab marks itself).
  let shown = null;
  function markTab() {
    if (!shown) return;
    const { page, left, right } = shown;
    const starts = (i) => i > 0 && chapters[i].page >= left && chapters[i].page <= right;
    let here = chapters.findIndex((c, i) => starts(i));
    if (here < 0) chapters.forEach((c, i) => { if (i > 0 && c.page <= right) here = i; });
    if (chosen > 0 && starts(chosen)) here = chosen;
    // The Cover tab is marked only while the cover is on show.
    if (page === 0) here = 0;
    tabs.forEach((b, i) => {
      b.classList.toggle('is-here', i === here);
      if (i === here) b.setAttribute('aria-current', 'true'); else b.removeAttribute('aria-current');
    });
  }

  // Open links the way the site does: other sites, Email and PDFs in a new tab;
  // pages of this site in place.
  window.__bookNavigate = (href) => {
    if (!href || href === '#') return;
    const a = document.createElement('a');
    a.href = href;
    if (/^(https?|mailto):|\.pdf$/i.test(href)) { a.target = '_blank'; a.rel = 'noopener'; }
    document.body.append(a);
    a.click();
    a.remove();
  };

  // Slide a closed book to the middle, and an open one back. A turn made
  // with a button slides while it turns; a drag slides once it lands, so the
  // page stays under the finger. Flutter moves its drawing the same way.
  window.__bookTurn = (phase, from, to, cause) => {
    if (cause === 'drag' && !peeking) { interacted = true; chosen = -1; }
    if (phase === 'start' && cause !== 'drag') setClosed(to);
    if (phase === 'end') setClosed(to);
    if (grip.isConnected) placeGrip();
  };

  prev.addEventListener('click', () => { if (available(prev)) { interacted = true; chosen = -1; window.__bookPrev?.(); } });
  next.addEventListener('click', () => { if (available(next)) { interacted = true; chosen = -1; window.__bookNext?.(); } });

  // Arrow keys turn pages while the book is mostly on screen (and not while
  // someone is typing in a form field).
  let inView = false;
  new IntersectionObserver(([e]) => {
    inView = e.intersectionRatio > 0.6;
    maybePeek();
  }, { threshold: [0, 0.6, 1] }).observe(frame);
  document.addEventListener('keydown', (e) => {
    if (!inView || textMode || e.altKey || e.ctrlKey || e.metaKey) return;
    if (e.target.closest?.('input, textarea, select, [contenteditable]')) return;
    if (e.key === 'ArrowRight') { interacted = true; chosen = -1; window.__bookNext?.(); e.preventDefault(); }
    if (e.key === 'ArrowLeft') { interacted = true; chosen = -1; window.__bookPrev?.(); e.preventDefault(); }
  });

  // The first time the book is properly on screen, lift its corner a little
  // as a hint that it can be turned. Once only, and not with reduced motion.
  let peeked = false;
  let peeking = false;
  function maybePeek() {
    if (peeked || !ready || !inView || interacted || reducedMotion) return;
    peeked = true;
    setTimeout(() => {
      if (!inView || interacted) return;
      peeking = true;
      window.__bookPeek?.();
      setTimeout(() => { peeking = false; }, 1500);
    }, 700);
  }

  // If the book can't load, fall back to the article.
  const giveUp = () => {
    if (ready) return;
    book.dataset.state = 'failed';
    document.documentElement.classList.remove('js');
    modeBtn.remove();
    linksFocusable(true);
  };

  // Fetch the book when its section is within a screen or so of view.
  let started = false;
  const start = () => {
    if (started) return;
    started = true;
    book.dataset.state = 'loading';
    const s = document.createElement('script');
    s.src = (host.dataset.bookBase || 'book/') + 'flutter_bootstrap.js';
    s.async = true;
    s.onerror = giveUp;
    document.body.append(s);
    setTimeout(giveUp, 25000);
  };
  if (!('IntersectionObserver' in window)) return start();
  const io = new IntersectionObserver((entries) => {
    if (entries.some((e) => e.isIntersecting)) { io.disconnect(); start(); }
  }, { rootMargin: '800px 0px' });
  io.observe(book);
})();
