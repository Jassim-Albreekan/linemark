import 'package:flutter/material.dart';

import 'glyphs.dart';
import 'line_icon.dart';

/// A bin that opens its lid while [onPressed] runs, such as while the app asks if you are sure.
class DeleteButton extends StatelessWidget {
  const DeleteButton({super.key, required this.tooltip, required this.onPressed});

  final String tooltip;
  final Future<void> Function() onPressed;

  @override
  Widget build(BuildContext context) => WhileOpen(
    builder: (context, open, during) => Pressing(
      child: IconButton(
        tooltip: tooltip,
        onPressed: () => during(onPressed),
        icon: LineIcon(Glyph.bin, active: open),
      ),
    ),
  );
}
