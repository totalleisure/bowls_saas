import 'package:flutter/material.dart';

Color captainManagedMaybeColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF493661)
    : const Color(0xFFEDE0FA);
