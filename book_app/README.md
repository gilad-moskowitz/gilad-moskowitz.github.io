# The About Me book

The page-turning book on the home page, a small Flutter web app built on the
[page_turn_animation](https://pub.dev/packages/page_turn_animation) package.

The book's words are not in this folder. `../book-host.js` reads them from the
home page's HTML (`../index.html`, the `#about-book` article) and hands them to the
app, so changing the text needs no rebuild. Without JavaScript, or with "Read as
text", visitors see that same article, styled by `../book.css`.

## Building

The built book is not in the repository: `../book/` is in `../.gitignore`. On
every push to `main`, the deploy workflow (`../.github/workflows/deploy.yml`)
builds it into the site with the Flutter version pinned there.

To preview the site locally, build the book into `../book/` from this folder:

```bash
flutter build web --release --no-web-resources-cdn --output=../book
```

Build it again after changing `lib/main.dart`, `web/flutter_bootstrap.js` or the
fonts. The page loads `flutter_bootstrap.js`, `main.dart.js`, `assets/` and
`canvaskit/canvaskit.*` or `canvaskit/chromium/canvaskit.*`, and nothing from
other sites; the rest of the build is not used. `../book-host.js` mounts the book
in the home page's `[data-book-host]` element and loads `book/flutter_bootstrap.js`.

Then serve the site over http, for example with `python3 -m http.server` in the
site's folder. Opened straight from disk, the browser blocks the book's files and
the book stays on its cover.

Literata is licensed under the SIL Open Font License (`fonts/Literata-OFL.txt`).
The résumé and the shared site styles use the copies the build puts in
`../book/assets/fonts/`, so build the book before previewing them locally.
