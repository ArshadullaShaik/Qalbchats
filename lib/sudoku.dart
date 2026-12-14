import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'local_store.dart';

enum Level {
  easy('Easy', 44),
  medium('Medium', 34),
  hard('Hard', 26);

  const Level(this.title, this.clues);
  final String title;
  final int clues;
}

class Puzzle {
  Puzzle._(this.level, this.solution, this.givens, this.cells);
  final Level level;
  final String solution, givens;
  final List<int> cells;
  final history = <(int, int)>[];
  int? selected;

  factory Puzzle.fresh(Level level) {
    // Permuting digits and row/column groups preserves the seed's unique solution.
    const seed =
        '000000010400000000020000000000050407008000300001090000300400200050100000000806000';
    const answer =
        '693784512487512936125963874932651487568247391741398625319475268856129743274836159';
    List<int> order() => [
      for (final g in ([0, 1, 2]..shuffle()))
        for (final i in ([0, 1, 2]..shuffle())) g * 3 + i,
    ];
    final rows = order(), columns = order();
    final digits = [1, 2, 3, 4, 5, 6, 7, 8, 9]..shuffle();
    final indices = [
      for (final row in rows)
        for (final col in columns) row * 9 + col,
    ];
    final solved = [for (final i in indices) digits[int.parse(answer[i]) - 1]];
    final cells = [
      for (int i = 0; i < 81; i++) seed[indices[i]] == '0' ? 0 : solved[i],
    ];
    final gaps = [
      for (int i = 0; i < 81; i++)
        if (cells[i] == 0) i,
    ]..shuffle();
    for (final i in gaps.skip(81 - level.clues)) {
      cells[i] = solved[i];
    }
    return Puzzle._(level, solved.join(), cells.join(), cells);
  }

  String encode() => jsonEncode([level.index, solution, givens, cells.join()]);
  factory Puzzle.restore(String data) {
    if (jsonDecode(data)
        case [int index, String solved, String fixed, String values]
        when index >= 0 &&
            index < Level.values.length &&
            RegExp(r'^[1-9]{81}$').hasMatch(solved) &&
            RegExp(r'^[0-9]{81}$').hasMatch(fixed) &&
            RegExp(r'^[0-9]{81}$').hasMatch(values)) {
      for (int i = 0; i < 81; i++) {
        if (fixed[i] != '0' &&
            (fixed[i] != values[i] || fixed[i] != solved[i])) {
          throw const FormatException();
        }
      }
      return Puzzle._(
        Level.values[index],
        solved,
        fixed,
        values.split('').map(int.parse).toList(),
      );
    }
    throw const FormatException('Invalid saved game');
  }

  bool get done => cells.join() == solution;
  bool editable(int i) => givens[i] == '0';
  bool related(int i, int j) =>
      i ~/ 9 == j ~/ 9 ||
      i % 9 == j % 9 ||
      (i ~/ 27 == j ~/ 27 && i % 9 ~/ 3 == j % 9 ~/ 3);
  bool conflict(int i) {
    if (cells[i] == 0) return false;
    for (int j = 0; j < 81; j++) {
      if (i != j && cells[i] == cells[j] && related(i, j)) return true;
    }
    return false;
  }

  void enter(int n) {
    final i = selected;
    if (i == null || !editable(i) || n < 0 || n > 9 || cells[i] == n || done) {
      return;
    }
    history.add((i, cells[i]));
    cells[i] = n;
  }

  void hint() {
    if (done) return;
    if (selected == null ||
        cells[selected!].toString() == solution[selected!]) {
      selected = List.generate(
        81,
        (i) => i,
      ).firstWhere((i) => cells[i].toString() != solution[i]);
    }
    enter(int.parse(solution[selected!]));
  }

  void undo() {
    if (history.isEmpty) return;
    final (i, old) = history.removeLast();
    cells[i] = old;
    selected = i;
  }
}

class Sudoku extends StatefulWidget {
  const Sudoku({
    super.key,
    required this.user,
    this.shortcut = '',
    this.openChats,
  });
  final String shortcut;
  final VoidCallback? openChats;
  final String user;
  @override
  State<Sudoku> createState() => _SudokuState();
}

class _SudokuState extends State<Sudoku> with WidgetsBindingObserver {
  String taps = '';
  Timer? expiry;
  String? feedback;

  void resetTaps() {
    expiry?.cancel();
    taps = '';
    feedback = null;
  }

  void retry(String message) {
    setState(() {
      resetTaps();
      feedback = message;
    });
    expiry = Timer(const Duration(seconds: 4), () => setState(resetTaps));
  }

  void tapDigit(int n) {
    expiry?.cancel();
    taps += n.toString();
    if (taps == widget.shortcut) {
      resetTaps();
      widget.openChats?.call();
    } else if (taps.length == 4) {
      retry('No match. Try all four digits again.');
    } else {
      setState(
        () => feedback =
            'Chats  ${'● ' * taps.length}${'○ ' * (4 - taps.length)}',
      );
      expiry = Timer(
        const Duration(seconds: 10),
        () => retry('Timed out. Enter all four digits again.'),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (feedback != null) setState(resetTaps);
  }

  @override
  void dispose() {
    resetTaps();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Puzzle? game;
  bool failed = false;
  String get storageKey => 'sudoku.${widget.user}';
  Future<void> saving = Future.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  Future<void> load() async {
    try {
      final raw = await LocalStore.storage.read(key: storageKey);
      if (!mounted) return;
      setState(
        () =>
            game = raw == null ? Puzzle.fresh(Level.easy) : Puzzle.restore(raw),
      );
      if (raw == null) save();
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void save() {
    final snapshot = game!.encode(), key = storageKey;
    saving = saving.then((_) async {
      try {
        await LocalStore.storage.write(key: key, value: snapshot);
        if (mounted && failed) setState(() => failed = false);
      } catch (_) {
        if (mounted) setState(() => failed = true);
      }
    });
  }

  void change(VoidCallback edit) {
    resetTaps();
    setState(edit);
    save();
  }

  Future<void> restart(Level level) async {
    if (feedback != null) setState(resetTaps);
    if (game != null && !game!.done && game!.cells.join() != game!.givens) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Start a new puzzle?'),
          content: const Text('Your current progress will be replaced.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep playing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('New puzzle'),
            ),
          ],
        ),
      );
      if (!mounted || yes != true) return;
    }
    change(() => game = Puzzle.fresh(level));
  }

  @override
  Widget build(BuildContext context) {
    final p = game;
    if (p == null) {
      return Center(
        child: failed
            ? TextButton(
                onPressed: () => restart(Level.easy),
                child: const Text('Save unavailable · Start fresh'),
              )
            : const CircularProgressIndicator(),
      );
    }
    final primary = Theme.of(context).colorScheme.primary;
    final left = p.cells.where((n) => n == 0).length;
    final selected = p.selected;
    final editable = selected != null && p.editable(selected) && !p.done;
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 490),
            child: Column(
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Sudoku',
                        style: TextStyle(
                          fontSize: 29,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -1,
                        ),
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'New puzzle',
                      onPressed: () => restart(p.level),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (final level in Level.values)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: TextButton(
                            style: TextButton.styleFrom(
                              backgroundColor: p.level == level
                                  ? primary
                                  : Colors.white,
                              foregroundColor: p.level == level
                                  ? Colors.white
                                  : const Color(0xff444250),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () =>
                                level == p.level ? null : restart(level),
                            child: Text(level.title),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Column(
                      children: [
                        for (int row = 0; row < 9; row++)
                          Expanded(
                            child: Row(
                              children: [
                                for (int col = 0; col < 9; col++)
                                  Expanded(
                                    child: cell(p, row * 9 + col, primary),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (failed)
                  TextButton(
                    onPressed: save,
                    child: const Text('Progress not saved · Retry'),
                  ),
                if (p.done) ...[
                  const Text(
                    'Puzzle solved!',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => restart(p.level),
                    child: const Text('Play again'),
                  ),
                ] else ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      feedback ??
                          (left == 0
                              ? 'Check the highlighted numbers'
                              : selected == null
                              ? 'Select an empty square to begin'
                              : '$left squares left'),
                      style: TextStyle(
                        color: feedback == null
                            ? const Color(0xff646374)
                            : primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (int n = 1; n <= 9; n++)
                        Expanded(
                          child: TextButton(
                            key: ValueKey('digit-$n'),
                            style: TextButton.styleFrom(
                              backgroundColor: Colors.white,
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(0, 52),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: editable
                                ? () => change(() => p.enter(n))
                                : selected == null &&
                                      widget.shortcut.isNotEmpty &&
                                      widget.openChats != null
                                ? () => tapDigit(n)
                                : null,
                            child: Text(
                              '$n',
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    children: [
                      TextButton.icon(
                        onPressed: p.history.isEmpty
                            ? null
                            : () => change(p.undo),
                        icon: const Icon(Icons.undo_rounded),
                        label: const Text('Undo'),
                      ),
                      TextButton.icon(
                        onPressed: editable && p.cells[selected] != 0
                            ? () => change(() => p.enter(0))
                            : null,
                        icon: const Icon(Icons.backspace_outlined),
                        label: const Text('Erase'),
                      ),
                      TextButton.icon(
                        onPressed: () => change(p.hint),
                        icon: const Icon(Icons.lightbulb_outline),
                        label: const Text('Hint'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget cell(Puzzle p, int i, Color primary) {
    final n = p.cells[i], sel = p.selected;
    final active = sel == i, wrong = p.conflict(i);
    final same = sel != null && n != 0 && p.cells[sel] == n;
    const bold = BorderSide(color: Color(0xffb8b6cb), width: 1.6);
    const light = BorderSide(color: Color(0xffe6e4ef), width: .7);
    void select() {
      resetTaps();
      setState(() => p.selected = active ? null : i);
    }

    return Semantics(
      label:
          'Row ${i ~/ 9 + 1}, column ${i % 9 + 1}, ${n == 0 ? "empty" : n}${p.editable(i) ? "" : ", given"}${wrong ? ", conflict" : ""}',
      button: true,
      selected: active,
      excludeSemantics: true,
      onTap: select,
      child: GestureDetector(
        key: ValueKey('cell-$i'),
        onTap: select,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? primary
                : wrong
                ? const Color(0xffffe1e4)
                : same
                ? const Color(0xffdfdcff)
                : sel != null && p.related(sel, i)
                ? const Color(0xfff0effc)
                : Colors.white,
            border: Border(
              right: i % 9 == 8
                  ? BorderSide.none
                  : i % 3 == 2
                  ? bold
                  : light,
              bottom: i >= 72
                  ? BorderSide.none
                  : i ~/ 9 % 3 == 2
                  ? bold
                  : light,
            ),
          ),
          child: FittedBox(
            child: Text(
              n == 0 ? '' : '$n',
              style: TextStyle(
                fontSize: 21,
                fontWeight: p.editable(i) ? FontWeight.w500 : FontWeight.w600,
                color: active
                    ? Colors.white
                    : wrong
                    ? const Color(0xffa31c37)
                    : p.editable(i)
                    ? primary
                    : const Color(0xff282738),
                decoration: wrong ? TextDecoration.underline : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
