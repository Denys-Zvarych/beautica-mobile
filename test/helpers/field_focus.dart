// Whether a text field holds the focus, i.e. whether the keyboard comes with it
// (phase 778 D9).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

bool fieldHasFocus(WidgetTester tester, Finder field) => tester
    .widget<EditableText>(
      find.descendant(
        of: field,
        matching: find.byType(EditableText),
        matchRoot: true,
      ),
    )
    .focusNode
    .hasFocus;
