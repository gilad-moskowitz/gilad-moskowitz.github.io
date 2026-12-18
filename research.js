// Research page: the shared nav's menu on phones, and wide formulas. The definition cards are in shared/reading.js.
(() => {
  "use strict";
  const burger = document.querySelector(".burger"), links = document.getElementById("links");
  burger.addEventListener("click", () => { const o = links.classList.toggle("open"); burger.setAttribute("aria-expanded", o); });
})();
// A wide formula scrolls sideways on a small screen; only then can it take focus, so keyboards can scroll it too.
(() => {
  const fit = () => {
    for (const m of document.querySelectorAll('math[display="block"]')) {
      if (m.scrollWidth > m.clientWidth + 1) m.setAttribute("tabindex", "0"); else m.removeAttribute("tabindex");
    }
  };
  addEventListener("resize", fit);
  document.addEventListener("click", e => { if (e.target.closest("button.term")) requestAnimationFrame(fit); });
  fit();
})();
