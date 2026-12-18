// Projects page: the shared nav's menu on phones.
(() => {
  "use strict";
  const burger = document.querySelector(".burger"), links = document.getElementById("links");
  burger.addEventListener("click", () => { const o = links.classList.toggle("open"); burger.setAttribute("aria-expanded", o); });
})();
