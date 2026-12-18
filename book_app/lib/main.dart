// The About Me book on the home page, embedded in its HTML.
//
// The HTML page is the source of truth. Before this app starts, the page
// collects its book sections into JSON on `window.__bookPages`. The app reads
// that, draws the pages with page_turn_animation, and talks to the page
// through a few `window.__book*` functions (page changes, turns, links).
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:page_turn_animation/page_turn_animation.dart';

@JS('__bookPages')
external JSString? get _pagesJson;

@JS('__bookPageChanged')
external JSFunction? get _pageChanged;

@JS('__bookReady')
external JSFunction? get _ready;

@JS('__bookNavigate')
external JSFunction? get _navigate;

@JS('__bookTurn')
external JSFunction? get _turn;

/// Where the book sits in the drawing area, as `[left, top, width, height]`
/// in CSS pixels. The drawing area is larger than the book so that a page
/// lifted past the book's edges, and its shadow, are not cut off.
@JS('__bookFrame')
external JSFunction? get _frameFn;

Rect? _readFrame() {
  final f = _frameFn;
  if (f == null) return null;
  final r = f.callAsFunction();
  if (r == null || !r.isA<JSArray>()) return null;
  final v = (r as JSArray<JSNumber>).toDart.map((n) => n.toDartDouble).toList();
  if (v.length < 4 || v[2] <= 0 || v[3] <= 0) return null;
  return Rect.fromLTWH(v[0], v[1], v[2], v[3]);
}

const _font = 'Literata';

/// Every page is laid out on a sheet this wide (in logical pixels), shaped
/// like the page, and then scaled to the page's real size, like a printed
/// page. Each page holds the same words on every screen: smaller screens
/// show them smaller, and nothing is cut off.
const _sheetWidth = 420.0;

/// The most the sheet may grow so that the longest page fits. A larger
/// sheet holds more, and once scaled to the page its type is smaller.
const _maxFit = 1.6;
const _paper = Color(0xFFFFFDF8);
const _paperEdge = Color(0xFFE7E0D2);
const _ink = Color(0xFF2F2F2F);
const _inkSoft = Color(0xFF6B6B6B);
const _accent = Color(0xFFB85A1B); // the basketball on the cover
const _link = Color(0xFF1F5FA8);
const _hatch = Color(0xFFDCD5C6);
const _card = Color(0xFFF8F2E7); // a paper card, a shade darker than the page
const _cloth = Color(0xFF22304A);
const _gilt = Color(0xFFD9C48F);

class BookPage {
  BookPage(Map<String, dynamic> j)
    : kind = j['kind'] as String? ?? 'text',
      title = j['title'] as String? ?? '',
      chapter = j['chapter'] as String? ?? '',
      head = j['head'] as String? ?? '',
      body = (j['body'] as List?)?.cast<String>() ?? const [],
      note = j['note'] as String? ?? '',
      caption = j['caption'] as String? ?? '',
      slot = j['slot'] as String? ?? '',
      src = j['src'] as String? ?? '',
      aspect = (j['aspect'] as num?)?.toDouble() ?? 1.5,
      links = [
        for (final l in (j['links'] as List?) ?? const [])
          (l['label'] as String, l['href'] as String),
      ],
      entries = [
        for (final e in (j['entries'] as List?) ?? const [])
          (e['label'] as String, (e['page'] as num).toInt()),
      ],
      items = [
        for (final i in (j['items'] as List?) ?? const [])
          (i['year'] as String, i['text'] as String),
      ],
      papers = [
        for (final p in (j['papers'] as List?) ?? const [])
          (
            venue: p['venue'] as String? ?? '',
            title: p['title'] as String? ?? '',
            authors: p['authors'] as String? ?? '',
            about: p['about'] as String? ?? '',
            links: [
              for (final l in (p['links'] as List?) ?? const [])
                (l['label'] as String, l['href'] as String),
            ],
          ),
      ];

  final String
  kind; // cover | contents | text | photo | timeline | papers | back
  final String title;
  final String chapter;
  final String head;
  final List<String> body;
  final String note;
  final String caption;
  final String slot;
  final String src;
  final double aspect;
  final List<(String, String)> links;
  final List<(String, int)> entries;
  final List<(String, String)> items;
  final List<Paper> papers;
}

/// A published paper, as the papers page lists it.
typedef Paper = ({
  String venue,
  String title,
  String authors,
  String about,
  List<(String, String)> links,
});

List<BookPage> _readPages() {
  final raw = _pagesJson?.toDart;
  if (raw == null || raw.isEmpty) return [];
  return (jsonDecode(raw) as List)
      .map((e) => BookPage(e as Map<String, dynamic>))
      .toList();
}

void main() => runApp(BookApp(pages: _readPages()));

/// Lets pages turn the book (contents entries).
class _Book extends InheritedWidget {
  const _Book({required this.goTo, required super.child});
  final void Function(int page) goTo;

  static _Book of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Book>()!;

  @override
  bool updateShouldNotify(_Book old) => false;
}

class BookApp extends StatefulWidget {
  const BookApp({super.key, required this.pages});
  final List<BookPage> pages;

  @override
  State<BookApp> createState() => _BookAppState();
}

class _BookAppState extends State<BookApp> with SingleTickerProviderStateMixin {
  final _controller = PageTurnController();
  bool _isBook = true;
  bool _peeking = false;
  bool _stopPeek = false;
  Offset _peekAt = Offset.zero;
  final _peekClock = Stopwatch()..start();
  static const _peekPointer = 7777;

  /// The book's place in the drawing area, as last laid out.
  Rect _frame = Rect.zero;

  /// How many times wider than [_sheetWidth] the sheet is, so that the
  /// longest page fits on it. Null until the pages have been measured.
  double? _fit;

  /// What each measured page needs, by page index.
  final Map<int, double> _needs = {};
  bool _measuring = false;

  /// Where a closed book sits: -1 while it is closed on its cover (the
  /// cover, the right half of the frame, then sits in the middle, where the
  /// open book's spine is), 1 while it is closed on its back cover (the left
  /// half, moved right to the middle), and 0 while it is open.
  late final AnimationController _closing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
    lowerBound: -1,
    upperBound: 1,
    value: -1,
  );
  static const _slide = Cubic(.2, .7, .2, 1);

  /// How far the book is moved sideways from its frame, in pixels.
  double get _shift => _isBook ? 0.25 * _frame.width * _closing.value : 0;

  /// The book has a back cover: its last page is one, and it falls on a
  /// left-hand page (odd), alone, as a closed book's back.
  bool get _hasBack =>
      widget.pages.length > 1 &&
      widget.pages.last.kind == 'back' &&
      (widget.pages.length - 1).isOdd;

  /// Where the book sits with [page] shown ([_closing]'s values).
  double _closedAt(int page) {
    if (!_isBook) return 0;
    if (page == 0) return -1;
    if (_hasBack && page == widget.pages.length - 1) return 1;
    return 0;
  }

  void _slideFor(int page) {
    final to = _closedAt(page);
    // A set duration: animateTo would otherwise shorten it in proportion to
    // the distance, over a range of 2.
    if (_closing.value != to) {
      _closing.animateTo(
        to,
        duration: const Duration(milliseconds: 650),
        curve: _slide,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_report);
    // Let the HTML buttons, tabs and arrow keys turn the pages.
    globalContext['__bookNext'] = (() {
      if (_controller.isAttached && _controller.hasNextPage) {
        _controller.nextPage();
      }
    }).toJS;
    globalContext['__bookPrev'] = (() {
      if (_controller.isAttached && _controller.hasPreviousPage) {
        _controller.previousPage();
      }
    }).toJS;
    globalContext['__bookGoTo'] = ((JSNumber page) => _goTo(
      page.toDartInt,
    )).toJS;
    globalContext['__bookPeek'] = (() {
      _peek();
    }).toJS;
    // A reader's press ends the hint at once, so their own drag isn't
    // ignored while the pretend finger holds the page.
    globalContext['__bookPeekStop'] = (() {
      if (!_peeking) return;
      _stopPeek = true;
      _peeking = false;
      GestureBinding.instance.handlePointerEvent(
        PointerCancelEvent(
          pointer: _peekPointer,
          device: _peekPointer,
          kind: PointerDeviceKind.touch,
          position: _peekAt,
          timeStamp: _peekClock.elapsed,
        ),
      );
    }).toJS;
    // The host page moved the book within the drawing area.
    globalContext['__bookRelayout'] = (() {
      if (mounted) setState(() {});
    }).toJS;
  }

  /// Picks the one sheet size for the whole book, once every page has been
  /// measured, then shows the book.
  void _settleFit() {
    if (_fit != null || !mounted) return;
    var fit = 1.0;
    for (final need in _needs.values) {
      if (need > fit) fit = need;
    }
    if (fit > _maxFit) {
      (globalContext['console'] as JSObject).callMethod(
        'warn'.toJS,
        'About-me book: the longest page needs ${fit.toStringAsFixed(2)}x '
                'the sheet, more than $_maxFit; it will be cut off.'
            .toJS,
      );
      fit = _maxFit;
    }
    // For checks from the page: the sheet size used, and each page's need.
    globalContext['__bookFit'] = fit.toJS;
    globalContext['__bookNeeds'] = jsonEncode({
      for (final e in _needs.entries) '${e.key}': e.value,
    }).toJS;
    setState(() => _fit = fit);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ready?.callAsFunction();
      _report();
    });
  }

  /// The pages whose length can vary. Photo pages fit any page.
  static bool _isMeasured(BookPage page) =>
      page.kind == 'text' ||
      page.kind == 'contents' ||
      page.kind == 'timeline' ||
      page.kind == 'papers';

  /// Lays every measured page out, unseen, on the starting sheet; each one
  /// reports how much larger the sheet would have to be for it to fit.
  Widget _measure(Size sheet, bool isBook) {
    if (!_measuring) {
      _measuring = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _settleFit());
    }
    return Offstage(
      child: Stack(
        children: [
          for (final (i, page) in widget.pages.indexed)
            if (_isMeasured(page))
              OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: sheet.width,
                maxWidth: sheet.width,
                minHeight: sheet.height,
                maxHeight: sheet.height,
                child: _Paper(
                  page: page,
                  index: i,
                  isBook: isBook,
                  sheet: sheet,
                  onNeed: (need) => _needs[i] = need,
                ),
              ),
        ],
      ),
    );
  }

  void _goTo(int page) {
    if (!_controller.isAttached) return;
    if (page < 0 || page >= widget.pages.length || page == _controller.page) {
      return;
    }
    _controller.animateToPage(page);
  }

  /// Lifts the corner of the page a little and lets it fall back, as a hint
  /// that the page can be dragged. Done with a pretend finger, so it is the
  /// package's own drag doing the work.
  Future<void> _peek() async {
    if (_peeking || !_controller.isAttached || !_controller.hasNextPage) return;
    if (_frame.isEmpty) return;
    _peeking = true;
    _stopPeek = false;
    final binding = GestureBinding.instance;
    const pointer = _peekPointer;
    final book = _frame.shift(Offset(_shift, 0));
    final start = Offset(book.right - 3, book.top + book.height * 0.88);
    final reach = Offset(
      -book.width * (_isBook ? 0.085 : 0.16),
      -book.height * 0.035,
    );
    _peekAt = start;
    binding.handlePointerEvent(
      PointerDownEvent(
        pointer: pointer,
        device: pointer,
        kind: PointerDeviceKind.touch,
        position: start,
        timeStamp: _peekClock.elapsed,
      ),
    );
    const steps = 20;
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 22));
      if (_stopPeek) return; // the reader took over; already cancelled
      final p = start + reach * Curves.easeOut.transform(i / steps);
      binding.handlePointerEvent(
        PointerMoveEvent(
          pointer: pointer,
          device: pointer,
          kind: PointerDeviceKind.touch,
          position: p,
          delta: p - _peekAt,
          timeStamp: _peekClock.elapsed,
        ),
      );
      _peekAt = p;
    }
    // Hold still before letting go, so it doesn't count as a flick.
    await Future<void>.delayed(const Duration(milliseconds: 320));
    if (_stopPeek) return;
    binding.handlePointerEvent(
      PointerUpEvent(
        pointer: pointer,
        device: pointer,
        kind: PointerDeviceKind.touch,
        position: _peekAt,
        timeStamp: _peekClock.elapsed,
      ),
    );
    _peeking = false;
  }

  void _report() {
    if (_pageChanged == null || !_controller.isAttached) return;
    globalContext.callMethodVarArgs('__bookPageChanged'.toJS, [
      _controller.page.toJS,
      widget.pages.length.toJS,
      _isBook.toJS,
      _controller.hasPreviousPage.toJS,
      _controller.hasNextPage.toJS,
    ]);
  }

  @override
  void dispose() {
    _closing.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: _accent,
      debugShowCheckedModeBanner: false,
      builder: (context, _) => _Book(
        goTo: _goTo,
        child: DefaultTextStyle(
          style: const TextStyle(
            fontFamily: _font,
            color: _ink,
            fontSize: 15,
            height: 1.55,
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              // The drawing area is larger than the book: the host page says
              // where in it the book's frame is.
              final frame = _readFrame() ?? (Offset.zero & box.biggest);
              _frame = frame;
              // A wide frame holds two facing pages, a tall one a single page
              // (phones).
              final isBook = frame.width > frame.height;
              if (isBook != _isBook) {
                _isBook = isBook;
                _closing.value = _closedAt(
                  _controller.isAttached ? _controller.page : 0,
                );
                WidgetsBinding.instance.addPostFrameCallback((_) => _report());
              }
              final pageWidth = isBook ? frame.width / 2 : frame.width;
              // Type is sized by scaling the whole page (see _sheetWidth), not
              // by the browser's text scale, so pages measure the same as they
              // draw.
              final media = MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.noScaling);
              final fit = _fit;
              if (fit == null) {
                final aspect = frame.height > 0
                    ? pageWidth / frame.height
                    : 0.71;
                return MediaQuery(
                  data: media,
                  child: _measure(
                    Size(_sheetWidth, _sheetWidth / aspect),
                    isBook,
                  ),
                );
              }
              final view = MediaQuery(
                data: media,
                child: PageTurnView.builder(
                  controller: _controller,
                  layout: isBook
                      ? const PageTurnLayout.book(cover: true)
                      : const PageTurnLayout.single(),
                  style: PageTurnStyle(
                    backgroundColor: _paper,
                    shadowOpacity: 0.6,
                    // The shadow falls on the table around the book too.
                    shadowBeyondPage: true,
                    segments: isBook ? 100 : 72,
                  ),
                  preloadPages: 2,
                  // A drag that starts within 15% of a page's free edge takes
                  // hold of the edge itself.
                  drag: const PageTurnDrag(freeEdgeGrip: 0.15),
                  onTurnStart: (d) {
                    // A turn from the buttons, tabs or contents slides a
                    // closed book to the middle (or back) as it turns; a drag
                    // waits until it lands, so the page stays under the finger.
                    if (d.cause != PageTurnCause.drag) _slideFor(d.to);
                    _turn?.callAsFunction(
                      null,
                      'start'.toJS,
                      d.from.toJS,
                      d.to.toJS,
                      d.cause.name.toJS,
                    );
                  },
                  onTurnEnd: (d) {
                    _slideFor(d.page);
                    _turn?.callAsFunction(
                      null,
                      'end'.toJS,
                      d.page.toJS,
                      d.page.toJS,
                      d.completed.toString().toJS,
                    );
                    _report();
                  },
                  itemCount: widget.pages.length,
                  itemBuilder: (context, i) {
                    final paper = _Paper(
                      page: widget.pages[i],
                      index: i,
                      isBook: isBook,
                    );
                    // The covers size themselves to the page already.
                    final kind = widget.pages[i].kind;
                    return kind == 'cover' || kind == 'back'
                        ? paper
                        : _Sheet(fit: fit, child: paper);
                  },
                ),
              );
              return Stack(
                children: [
                  AnimatedBuilder(
                    animation: _closing,
                    builder: (context, child) => Positioned(
                      left: frame.left + _shift,
                      top: frame.top,
                      width: frame.width,
                      height: frame.height,
                      child: child!,
                    ),
                    child: view,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// One sheet of paper: running head, content and page number.
class _Paper extends StatelessWidget {
  const _Paper({
    required this.page,
    required this.index,
    required this.isBook,
    this.sheet = Size.zero,
    this.onNeed,
  });
  final BookPage page;
  final int index;
  final bool isBook;

  /// While measuring: the sheet the page is laid out on, and where to report
  /// how much larger it would have to be for the page to fit.
  final Size sheet;
  final ValueChanged<double>? onNeed;

  @override
  Widget build(BuildContext context) {
    if (page.kind == 'cover') return _Cover(page: page);
    if (page.kind == 'back') return _BackCover(page: page);
    final number = index;
    // Left-hand pages carry odd numbers.
    final onLeft = isBook && number.isOdd;
    final align = !isBook
        ? TextAlign.center
        : onLeft
        ? TextAlign.left
        : TextAlign.right;
    final content = switch (page.kind) {
      'contents' => _Contents(page: page),
      'photo' => _Plate(page: page),
      'timeline' => _Timeline(page: page),
      'papers' => _Papers(page: page),
      _ => _Text(page: page),
    };
    const small = TextStyle(
      fontSize: 11,
      color: _inkSoft,
      fontStyle: FontStyle.italic,
      height: 1,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _paper,
        border: Border.all(color: _paperEdge),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 18, 30, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              onLeft || !isBook ? 'About Gilad' : page.head,
              textAlign: align,
              style: small,
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ClipRect(
                child: onNeed == null
                    ? content
                    : _FitProbe(sheet: sheet, onNeed: onNeed!, child: content),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$number',
              textAlign: align,
              style: const TextStyle(fontSize: 11, color: _inkSoft),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lays a page out on a sheet [fit] times [_sheetWidth] wide, shaped like
/// the page, and scales the sheet to the page's real size.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.fit, required this.child});
  final double fit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (!box.hasBoundedWidth ||
            !box.hasBoundedHeight ||
            box.maxWidth == 0) {
          return child;
        }
        final width = _sheetWidth * fit;
        final height = width * box.maxHeight / box.maxWidth;
        return FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(width: width, height: height, child: child),
        );
      },
    );
  }
}

/// Lays its child out as usual, and reports how many times larger the sheet
/// would have to be for the child to fit. The sheet's margins, running head
/// and page number keep their size on a larger sheet, so a sheet k times as
/// large gives the content (k - 1) sheets more room each way.
class _FitProbe extends SingleChildRenderObjectWidget {
  const _FitProbe({required this.sheet, required this.onNeed, super.child});
  final Size sheet;
  final ValueChanged<double> onNeed;

  @override
  _RenderFitProbe createRenderObject(BuildContext context) =>
      _RenderFitProbe(sheet, onNeed);

  @override
  void updateRenderObject(BuildContext context, _RenderFitProbe probe) {
    probe
      ..sheet = sheet
      ..onNeed = onNeed;
  }
}

class _RenderFitProbe extends RenderProxyBox {
  _RenderFitProbe(this.sheet, this.onNeed);
  Size sheet;
  ValueChanged<double> onNeed;

  @override
  void performLayout() {
    super.performLayout();
    final content = child;
    if (content == null) return;
    final width = constraints.maxWidth;
    final height = constraints.maxHeight;
    bool fits(double k) =>
        content.getMaxIntrinsicHeight(width + (k - 1) * sheet.width) <=
        height + (k - 1) * sheet.height + 0.5;
    var need = 1.0;
    if (!fits(1)) {
      // Search up to well past _maxFit, so an overlong page is reported.
      var low = 1.0, high = 3.0;
      for (var i = 0; i < 16; i++) {
        final mid = (low + high) / 2;
        if (fits(mid)) {
          high = mid;
        } else {
          low = mid;
        }
      }
      need = high;
    }
    onNeed(need);
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.page});
  final BookPage page;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        return DecoratedBox(
          decoration: const BoxDecoration(color: _cloth),
          child: Padding(
            padding: EdgeInsets.all(w * 0.035),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: _gilt.withValues(alpha: 0.7)),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  w * 0.08,
                  w * 0.09,
                  w * 0.08,
                  w * 0.08,
                ),
                child: Column(
                  children: [
                    Text(
                      page.title,
                      textAlign: TextAlign.center,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: w * 0.075,
                        fontWeight: FontWeight.w600,
                        color: _gilt,
                        height: 1.15,
                        letterSpacing: 0.5,
                      ),
                    ),
                    SizedBox(height: w * 0.02),
                    Text(
                      page.body.isEmpty ? '' : page.body.first,
                      textAlign: TextAlign.center,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: w * 0.037,
                        fontStyle: FontStyle.italic,
                        color: _gilt.withValues(alpha: 0.85),
                      ),
                    ),
                    SizedBox(height: w * 0.07),
                    Expanded(
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 700 / 919,
                          child: Container(
                            padding: EdgeInsets.all(w * 0.018),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF6F0E2),
                              border: Border.all(color: _gilt),
                            ),
                            child: page.src.isEmpty
                                ? const PhotoPlaceholder(label: 'ILLUSTRATION')
                                : Image.network(page.src, fit: BoxFit.cover),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The back cover: cloth and gilt like the front, with the page's title,
/// its paragraphs and its links. Sized to the page, like the front.
class _BackCover extends StatelessWidget {
  const _BackCover({required this.page});
  final BookPage page;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final soft = _gilt.withValues(alpha: 0.85);
        return DecoratedBox(
          decoration: const BoxDecoration(color: _cloth),
          child: Padding(
            padding: EdgeInsets.all(w * 0.035),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: _gilt.withValues(alpha: 0.7)),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  w * 0.09,
                  w * 0.09,
                  w * 0.09,
                  w * 0.08,
                ),
                child: Column(
                  children: [
                    const Spacer(flex: 2),
                    Text(
                      page.title,
                      textAlign: TextAlign.center,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: w * 0.075,
                        fontWeight: FontWeight.w600,
                        color: _gilt,
                        height: 1.15,
                        letterSpacing: 0.5,
                      ),
                    ),
                    SizedBox(height: w * 0.04),
                    Container(
                      width: w * 0.1,
                      height: 1.5,
                      color: _gilt.withValues(alpha: 0.7),
                    ),
                    SizedBox(height: w * 0.05),
                    for (final p in page.body) ...[
                      Text(
                        p,
                        textAlign: TextAlign.center,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: w * 0.042,
                          height: 1.6,
                          color: soft,
                        ),
                      ),
                      SizedBox(height: w * 0.035),
                    ],
                    if (page.links.isNotEmpty) ...[
                      SizedBox(height: w * 0.025),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: w * 0.025,
                        runSpacing: w * 0.025,
                        children: [
                          for (final (label, href) in page.links)
                            _GiltChip(label: label, href: href, w: w),
                        ],
                      ),
                    ],
                    const Spacer(flex: 3),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A link on the back cover: gilt on cloth.
class _GiltChip extends StatelessWidget {
  const _GiltChip({required this.label, required this.href, required this.w});
  final String label;
  final String href;

  /// The cover's width, which the chip is sized by.
  final double w;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _navigate?.callAsFunction(null, href.toJS),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: w * 0.04,
            vertical: w * 0.015,
          ),
          decoration: BoxDecoration(
            border: Border.all(color: _gilt.withValues(alpha: 0.75)),
            borderRadius: BorderRadius.circular(w * 0.06),
          ),
          child: Text(
            label,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              color: _gilt,
              fontSize: w * 0.038,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
        ),
      ),
    );
  }
}

/// Chapter label, title and a short rule.
class _Heading extends StatelessWidget {
  const _Heading({required this.page});
  final BookPage page;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (page.chapter.isNotEmpty) ...[
          Text(
            page.chapter.toUpperCase(),
            style: const TextStyle(
              fontSize: 11,
              letterSpacing: 2,
              color: _accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          page.title,
          style: const TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 10),
        Container(width: 36, height: 2, color: _accent),
        const SizedBox(height: 14),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 12.5,
      fontStyle: FontStyle.italic,
      color: _inkSoft,
    ),
  );
}

class _Text extends StatelessWidget {
  const _Text({required this.page});
  final BookPage page;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Heading(page: page),
        for (final p in page.body) ...[Text(p), const SizedBox(height: 10)],
        if (page.links.isNotEmpty) ...[
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, href) in page.links)
                _LinkChip(label: label, href: href),
            ],
          ),
        ],
        const Spacer(),
        if (page.note.isNotEmpty) _Note(page.note),
      ],
    );
  }
}

class _LinkChip extends StatelessWidget {
  const _LinkChip({
    required this.label,
    required this.href,
    this.small = false,
  });
  final String label;
  final String href;

  /// The smaller size, used on the paper cards.
  final bool small;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _navigate?.callAsFunction(null, href.toJS),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: small
              ? const EdgeInsets.symmetric(horizontal: 9, vertical: 2)
              : const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            border: Border.all(color: _link.withValues(alpha: 0.5)),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: _link,
              fontSize: small ? 12 : 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _Contents extends StatelessWidget {
  const _Contents({required this.page});
  final BookPage page;

  @override
  Widget build(BuildContext context) {
    final goTo = _Book.of(context).goTo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(page: page),
        for (final (label, target) in page.entries)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => goTo(target),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(label),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(bottom: 6),
                        child: CustomPaint(painter: _Dots(), size: Size(0, 2)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text('$target', style: const TextStyle(color: _accent)),
                  ],
                ),
              ),
            ),
          ),
        const Spacer(),
        if (page.note.isNotEmpty) _Note(page.note),
      ],
    );
  }
}

class _Dots extends CustomPainter {
  const _Dots();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = _inkSoft.withValues(alpha: 0.6);
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawCircle(Offset(x + 1, size.height / 2), 0.9, p);
    }
  }

  @override
  bool shouldRepaint(_Dots old) => false;
}

class _Plate extends StatelessWidget {
  const _Plate({required this.page});
  final BookPage page;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (page.title.isNotEmpty) _Heading(page: page),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: page.aspect,
              child: page.src.isEmpty
                  ? PhotoPlaceholder(label: page.slot)
                  : Image.network(page.src, fit: BoxFit.cover),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          page.caption,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            fontStyle: FontStyle.italic,
            color: _inkSoft,
          ),
        ),
      ],
    );
  }
}

/// A page of published papers: one card each, with where it appeared, its
/// title, its coauthors and its links.
class _Papers extends StatelessWidget {
  const _Papers({required this.page});
  final BookPage page;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(page: page),
        for (final paper in page.papers) ...[
          _PaperCard(paper: paper),
          const SizedBox(height: 10),
        ],
        const Spacer(),
        if (page.note.isNotEmpty) _Note(page.note),
      ],
    );
  }
}

class _PaperCard extends StatelessWidget {
  const _PaperCard({required this.paper});
  final Paper paper;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 10, 13, 11),
      decoration: BoxDecoration(
        color: _card,
        border: Border.all(color: _paperEdge),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            paper.venue.toUpperCase(),
            style: const TextStyle(
              fontSize: 9.5,
              height: 1.3,
              letterSpacing: 1.1,
              color: _accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            paper.title,
            style: const TextStyle(
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            paper.authors,
            style: const TextStyle(
              fontSize: 12,
              height: 1.35,
              fontStyle: FontStyle.italic,
              color: _inkSoft,
            ),
          ),
          if (paper.about.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              paper.about,
              style: const TextStyle(fontSize: 12.5, height: 1.45),
            ),
          ],
          if (paper.links.isNotEmpty) ...[
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (label, href) in paper.links)
                  _LinkChip(label: label, href: href, small: true),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.page});
  final BookPage page;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Heading(page: page),
        for (final (i, (year, text)) in page.items.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    year,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _accent,
                      fontSize: 14,
                    ),
                  ),
                ),
                SizedBox(
                  width: 18,
                  child: CustomPaint(
                    painter: _Rail(
                      first: i == 0,
                      last: i == page.items.length - 1,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: Text(text, style: const TextStyle(fontSize: 14)),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Rail extends CustomPainter {
  const _Rail({required this.first, required this.last});
  final bool first;
  final bool last;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    const dotY = 11.0;
    final line = Paint()
      ..color = _hatch
      ..strokeWidth = 2;
    canvas.drawLine(
      Offset(x, first ? dotY : 0),
      Offset(x, last ? dotY : size.height),
      line,
    );
    canvas.drawCircle(Offset(x, dotY), 5, Paint()..color = _paper);
    canvas.drawCircle(
      Offset(x, dotY),
      4.5,
      Paint()
        ..color = _accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_Rail old) => old.first != first || old.last != last;
}

/// A dedicated photo placeholder: hatched, labelled with its slot and shape.
class PhotoPlaceholder extends StatelessWidget {
  const PhotoPlaceholder({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _Hatch(_hatch),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          color: _paper,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11,
              color: _inkSoft,
              letterSpacing: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _Hatch extends CustomPainter {
  const _Hatch(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    canvas.drawRect(Offset.zero & size, p..style = PaintingStyle.stroke);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var x = -size.height; x < size.width; x += 14) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Hatch old) => old.color != color;
}
