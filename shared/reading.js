// Definition cards, shared by the research page and the Sylver Coinage page (styles in cards.css). A click (or tap, or Enter)
// opens the card just under the word; with a mouse, resting on the word opens it too. It closes on its own: click or
// tap anywhere else, press Esc, open another word, or move the mouse away if it was opened by resting on the word. The
// card always shows everything (no scrolling inside it); if it doesn't fit on screen, the page scrolls just enough to
// show it, keeping its top in view.
(() => {
  "use strict";
  const mouse = matchMedia("(hover: hover) and (pointer: fine)");
  const navH = () => (document.querySelector(".nav")?.offsetHeight || 0) + 8;
  const place = (term, card) => {
    const r = term.getBoundingClientRect(), w = card.offsetWidth, h = card.offsetHeight;
    const left = Math.min(Math.max(12, r.left - 12), innerWidth - w - 12);
    let top = r.bottom + 8;
    if (top + h > innerHeight - 8 && r.top - h - 8 > navH()) top = r.top - h - 8;   // no room below but room above
    card.style.left = left + scrollX + "px";
    card.style.top = top + scrollY + "px";
  };
  // Scroll only as far as needed to show the whole card, but never past its top.
  const reveal = card => {
    const b = card.getBoundingClientRect();
    const by = Math.min(b.bottom - innerHeight + 12, b.top - navH());
    if (by > 0) scrollBy({ top: by, behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" });
  };
  for (const term of document.querySelectorAll("button.term[popovertarget]")) {
    const card = document.getElementById(term.getAttribute("popovertarget"));
    let byHover = false, openT = 0, closeT = 0;
    const isOpen = () => card.matches(":popover-open");
    card.addEventListener("beforetoggle", e => { if (e.newState === "open") card.style.visibility = "hidden"; });
    card.addEventListener("toggle", e => {
      const open = e.newState === "open";
      term.classList.toggle("on", open);
      if (open) { place(term, card); card.style.visibility = ""; if (!byHover) reveal(card); } else byHover = false;
    });
    addEventListener("resize", () => { if (isOpen()) place(term, card); });
    // Resting the mouse on the word opens the card; leaving the word and the card closes it again.
    const rest = () => {
      if (!mouse.matches) return;
      clearTimeout(closeT);
      if (!isOpen()) openT = setTimeout(() => { byHover = true; card.showPopover(); }, 300);
    };
    const leave = () => {
      clearTimeout(openT);
      if (byHover) closeT = setTimeout(() => { if (byHover && isOpen()) card.hidePopover(); }, 250);
    };
    term.addEventListener("mouseenter", rest);
    term.addEventListener("mouseleave", leave);
    card.addEventListener("mouseenter", () => clearTimeout(closeT));
    card.addEventListener("mouseleave", leave);
    // A click on a word whose card the mouse already opened keeps it open (instead of toggling it shut).
    term.addEventListener("click", e => {
      clearTimeout(openT);
      if (byHover && isOpen()) { e.preventDefault(); byHover = false; }
    });
  }
})();
