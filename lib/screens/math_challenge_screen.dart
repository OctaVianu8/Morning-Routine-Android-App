import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/components.dart';

/// Escape hatch for the ring screen. Pops `true` once every problem is solved;
/// a wrong answer restarts from problem 1 with fresh problems.
class MathChallengeScreen extends StatefulWidget {
  const MathChallengeScreen({super.key, required this.problems});
  final int problems;

  @override
  State<MathChallengeScreen> createState() => _MathChallengeScreenState();
}

class _Problem {
  _Problem(this.a, this.b, this.c);
  final int a, b, c;
  int get answer => a * b + c;
  String get text => '$a × $b + $c';
}

class _MathChallengeScreenState extends State<MathChallengeScreen> {
  final _rng = Random();
  final _ctrl = TextEditingController();
  late List<_Problem> _problems;
  int _index = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _problems = _generate();
  }

  List<_Problem> _generate() => List.generate(
        max(1, widget.problems),
        (_) => _Problem(10 + _rng.nextInt(90), 2 + _rng.nextInt(8), 100 + _rng.nextInt(900)),
      );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final v = int.tryParse(_ctrl.text.trim());
    if (v == null) return;
    _ctrl.clear();
    if (v == _problems[_index].answer) {
      if (_index + 1 >= _problems.length) {
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        _index++;
        _error = null;
      });
    } else {
      HapticFeedback.heavyImpact();
      setState(() {
        _index = 0;
        _problems = _generate();
        _error = 'Wrong! Back to problem 1 with new numbers.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _problems.length;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(false);
      },
      child: Scaffold(
        backgroundColor: Palette.deepest,
        appBar: AppBar(
          title: const Text('Prove you are awake'),
          leading: BackButton(onPressed: () => Navigator.of(context).pop(false)),
        ),
        body: SafeArea(
          // Scrolls: with the keyboard open or large text it is taller than the screen.
          child: Center(
            child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.s24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Problem ${_index + 1} of $total',
                    textAlign: TextAlign.center,
                    style: TypeScale.section
                        .copyWith(color: Palette.textSecondary)),
                const SizedBox(height: Space.s12),
                // One segment per problem; solved ones fill with the accent.
                Row(children: [
                  for (var i = 0; i < total; i++) ...[
                    if (i > 0) const SizedBox(width: Space.s4),
                    Expanded(
                      child: SizedBox(
                        height: Space.s8,
                        child: ColoredBox(
                          color: i < _index ? Palette.positive : Palette.raised,
                        ),
                      ),
                    ),
                  ],
                ]),
                const SizedBox(height: Space.s40),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(_problems[_index].text,
                      style: TypeScale.scoreboard.copyWith(fontSize: 72)),
                ),
                const SizedBox(height: Space.s24),
                Plate(
                  padding: const EdgeInsets.symmetric(
                      horizontal: Space.s16, vertical: Space.s8),
                  child: TextField(
                    controller: _ctrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textAlign: TextAlign.center,
                    cursorColor: Palette.accent,
                    style: TypeScale.number.copyWith(fontSize: 48),
                    decoration: const InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: 'Answer',
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                const SizedBox(height: Space.s12),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: Space.s24),
                  child: Text(_error ?? '',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Palette.negative)),
                ),
                const SizedBox(height: Space.s8),
                FilledButton(onPressed: _submit, child: const Text('Submit')),
              ],
            ),
          ),
          ),
        ),
      ),
    );
  }
}
