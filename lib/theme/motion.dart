import 'package:flutter/widgets.dart';

/// True when animations should be skipped (system setting or the app's own
/// reduce-motion override, both surfaced through MediaQuery by app.dart).
bool motionReduced(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// [d] or [Duration.zero] when motion is reduced.
Duration motionDuration(BuildContext context, Duration d) =>
    motionReduced(context) ? Duration.zero : d;
