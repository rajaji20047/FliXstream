import 'package:flutter/material.dart';

/// The app-wide navigator key, owned here so deep links (and anything else
/// that needs a navigator before a widget exists) do not depend on a
/// messaging service.
final GlobalKey<NavigatorState> appNavigatorKey =
    GlobalKey<NavigatorState>();
