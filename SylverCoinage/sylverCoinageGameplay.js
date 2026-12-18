/* Sylver Coinage page: the game itself. The rules and the bots are in sylverCoinageRules.js.
 *
 * Each opponent (a human, or one of the four bots) keeps its own match for the visit:
 * the game in progress or just finished, the game number and the score. Switching
 * opponents puts one match away and brings the other back, so you can switch at any
 * time. Nothing is stored: reloading the page starts afresh. */
(() => {
  "use strict";
  const { Position, botMove, Dictionary, MAX_MOVE } = window.Sylver;
  const $ = id => document.getElementById(id);
  const LIST_LIMIT = 500;                 // the moves left are listed once there are at most this many

  const fresh = () => ({ game: 0, wins: [0, 0], moves: [], penalties: [0, 0] });
  const matches = {};                     // one match per opponent: "human", "hard", "medium", "easy", "unknowable"
  let lastBot = "hard";                   // the bot Play Bot goes back to
  let current = null;                     // the opponent on screen
  let m = null, pos = new Position([]);   // its match, and the position in its game
  let dict = null, dictState = "none";    // none | loading | ready | failed

  // Player 1 starts odd-numbered games, so move i was made by player (game + i) % 2.
  const toMove = () => (m.game + m.moves.length) % 2;
  const madeBy = i => (m.game + i) % 2;
  const over = () => m.moves.length > 0 && m.moves[m.moves.length - 1] === 1;
  const isBot = p => current !== "human" && p === 1;
  const Name = p => current === "human" ? `Player ${p + 1}` : (p ? "The bot" : "You");
  const name = p => current === "human" ? `Player ${p + 1}` : (p ? "the bot" : "you");
  const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };

  /* ---- Flow ---- */
  function showGame(on) {
    $("rules").hidden = on; $("start").hidden = on; $("game").hidden = !on;
    $("main").scrollIntoView({ block: "start" });
  }
  function open(key) {
    current = key;
    if (key !== "human") lastBot = key;
    m = matches[key] || (matches[key] = fresh());
    pos = new Position(m.moves);
    $("note").textContent = "";
    if ($("game").hidden) showGame(true);
    botTurn();                            // the bot opens even-numbered games
    render();
  }
  function newGame() {
    m.game += 1; m.moves = []; m.penalties = [0, 0];
    pos = new Position([]);
    $("note").textContent = "";
    botTurn();
    render();
  }

  // One attempt by the player whose turn it is. An illegal move is a penalty; the third names 1.
  function attempt(x) {
    const p = toMove();
    if (pos.legal(x)) {
      pos = pos.after(x); m.moves.push(x);
      if (x === 1) m.wins[1 - p] += 1;
      return true;
    }
    m.penalties[p] += 1;
    $("note").textContent = `${x} can already be made from the numbers named, so it isn’t allowed (penalty ${m.penalties[p]} of 3 for ${name(p)}).`;
    if (m.penalties[p] >= 3) {
      $("note").textContent = `${Name(p)} made 3 illegal moves, which counts as naming 1.`;
      pos = pos.after(1); m.moves.push(1); m.wins[1 - p] += 1;
    }
    return false;
  }
  // The bot answers straight away. (The bots only make legal moves; the guard is a safety net.)
  function botTurn() {
    let guard = 0;
    while (!over() && isBot(toMove()) && guard++ < 3) attempt(botMove(current, pos));
  }
  function humanMove(x) {
    if (over() || isBot(toMove())) return;
    $("note").textContent = "";
    attempt(x);
    botTurn();
    render();
  }

  /* ---- Drawing ---- */
  function render() {
    const p = toMove(), done = over(), n = m.moves.length, bot = current !== "human";

    $("selectBot").hidden = !bot;
    $("switchNote").hidden = !bot;
    for (const r of document.querySelectorAll('input[name="bot"]')) r.checked = r.value === current;

    $("gameNumber").textContent = `Game ${m.game + 1}`;
    $("currentTurn").textContent = done ? "Game over" : bot ? "Your turn" : `Player ${p + 1}’s turn`;
    const score = $("score");
    score.textContent = "";
    for (const q of [0, 1]) {
      const d = el("div", `player p${q}` + (!done && q === p ? " active" : ""));
      d.append(el("span", "pname", Name(q)), el("span", "sr", ", games won: "), el("span", "wins", String(m.wins[q])));
      score.append(d);
    }

    // The last move, or in a bot game your move and the bot's answer together.
    let last = "";
    if (!done && n) {
      const x = m.moves[n - 1], by = madeBy(n - 1);
      if (!bot) last = `${Name(by)} named ${x}.`;
      else if (by === 1 && n >= 2) last = `You named ${m.moves[n - 2]}, and the bot answered ${x}.`;
      else last = by === 1 ? `The bot opened with ${x}.` : `You named ${x}.`;
    }
    $("lastMove").textContent = last;

    const named = $("named");
    named.textContent = "";
    m.moves.forEach((x, i) => {
      const li = el("li", `p${madeBy(i)}`, String(x));
      li.append(el("span", "sr", ` (${name(madeBy(i))})`));
      named.append(li);
    });
    $("namedEmpty").hidden = n > 0;

    const grid = $("moveGrid"), left = $("remainingMoves");
    grid.textContent = "";
    $("leftCount").textContent = "";
    if (done) left.textContent = "";
    else if (!pos.finite) left.textContent = n
      ? "Infinitely many, until the numbers named have no common factor above 1."
      : "Infinitely many. Any number can be named first.";
    else {
      const k = pos.count();
      $("leftCount").textContent = k.toLocaleString("en-US");
      if (k > LIST_LIMIT) left.textContent = `They’re listed here once ${LIST_LIMIT} or fewer are left.`;
      else {
        left.textContent = "";
        for (const x of pos.gaps()) {
          const b = el("button", null, String(x));
          b.type = "button"; b.dataset.move = x;
          grid.append(b);
        }
      }
    }

    const has = q => `${name(q)} ${bot && q === 0 ? "have" : "has"} ${m.penalties[q]}`;
    $("penalties").textContent = !done && (m.penalties[0] || m.penalties[1])
      ? `Penalties: ${has(0)}, ${has(1)}. A third counts as naming 1.` : "";
    const loser = madeBy(n - 1), winner = name(1 - loser);
    $("gameOver").textContent = done
      ? `${Name(loser)} named 1, so ${winner} ${winner === "you" ? "win" : "wins"}! Press New game to play again.` : "";
    $("restart").classList.toggle("primary", done);
    $("playMove").disabled = $("move").disabled = done;
    // At the end only the result and the numbers named stay; New game is the way on.
    $("moveForm").hidden = $("leftLabel").hidden = left.hidden = $("hintToggle").closest("p").hidden = done;
    renderHint();
  }

  // Hover or focus on a move: mark it and the moves it would rule out.
  function showCovers(x) {
    const next = pos.after(x);
    for (const b of $("moveGrid").children) {
      const y = Number(b.dataset.move);
      b.classList.toggle("covered", y === x || next.makes(y));
    }
  }
  function clearCovers() { for (const b of $("moveGrid").children) b.classList.remove("covered"); }

  /* ---- Recommended move (endgame dictionary) ---- */
  function loadDictionary() {
    if (dictState !== "none") return;
    dictState = "loading";
    fetch($("game").dataset.dictionary || "endgame.json")
      .then(r => { if (!r.ok) throw new Error(r.status); return r.json(); })
      .then(j => { dict = new Dictionary(j); dictState = "ready"; renderHint(); })
      .catch(() => { dictState = "failed"; renderHint(); });
  }
  function renderHint() {
    const hint = $("hint");
    for (const b of $("moveGrid").children) b.classList.remove("best");
    hint.hidden = !$("hintToggle").checked || current === null || over();
    if (hint.hidden) return;
    if (dictState === "none") loadDictionary();
    if (dictState === "loading") { hint.textContent = "Loading the endgame dictionary…"; return; }
    if (dictState === "failed") { hint.textContent = "The endgame dictionary didn’t load. Please try again later."; return; }
    const a = dict.advise(pos), cover = `The dictionary covers positions with ${dict.max} or fewer moves left.`;
    if (a.state === "infinite") hint.textContent = `No recommendation yet: infinitely many moves are left. ${cover}`;
    else if (a.state === "far") hint.textContent = `No recommendation yet: ${a.left.toLocaleString("en-US")} moves are left. ${cover}`;
    else if (a.state === "forced") hint.textContent = "Only 1 is left, so this move loses.";
    else if (a.state === "losing") hint.textContent = "No winning move here: against best play, every move loses.";
    else {
      hint.textContent = `Recommended move: ${a.move}. It leaves your opponent a losing position.`
        + (a.others.length ? ` Other winning moves: ${a.others.join(", ")}.` : "");
      const b = $("moveGrid").querySelector(`[data-move="${a.move}"]`);
      if (b) b.classList.add("best");
    }
  }

  /* ---- Wiring ---- */
  const focusNext = () => (over() ? $("restart") : $("move")).focus();
  $("playHuman").addEventListener("click", () => { open("human"); focusNext(); });
  $("playBot").addEventListener("click", () => { open(lastBot); focusNext(); });
  for (const r of document.querySelectorAll('input[name="bot"]')) r.addEventListener("change", () => { if (r.checked) open(r.value); });
  $("restart").addEventListener("click", () => { newGame(); $("move").focus(); });
  $("reset").addEventListener("click", () => showGame(false));   // back to the rules; every game is kept
  $("hintToggle").addEventListener("change", renderHint);
  $("moveForm").addEventListener("submit", e => {
    e.preventDefault();
    const raw = $("move").value.trim();
    $("move").value = "";
    const x = /^\d{1,15}$/.test(raw) ? Number(raw) : NaN;
    if (!(x >= 1)) { $("note").textContent = "Please enter a whole number (1 or more)."; return; }
    // Large numbers are fine once finitely many moves are left; before that they'd make
    // the position too big to work out quickly.
    if (!pos.finite && x > MAX_MOVE) {
      $("note").textContent = `This version takes numbers up to ${MAX_MOVE.toLocaleString("en-US")} while infinitely many moves are left.`;
      return;
    }
    humanMove(x);
    focusNext();
  });
  const grid = $("moveGrid");
  grid.addEventListener("click", e => { const b = e.target.closest("button"); if (b) { humanMove(Number(b.dataset.move)); focusNext(); } });
  grid.addEventListener("mouseover", e => { const b = e.target.closest("button"); if (b) showCovers(Number(b.dataset.move)); });
  grid.addEventListener("mouseleave", clearCovers);
  grid.addEventListener("focusin", e => { const b = e.target.closest("button"); if (b) showCovers(Number(b.dataset.move)); });
  grid.addEventListener("focusout", clearCovers);

  // Shared nav: the menu on phones.
  const burger = document.querySelector(".burger"), links = $("links");
  burger.addEventListener("click", () => { const o = links.classList.toggle("open"); burger.setAttribute("aria-expanded", o); });
})();
