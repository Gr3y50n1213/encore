// The Material library, in one place.
//
// Flutter 3.47 deprecated package:flutter/material.dart in favour of the
// material_ui package. go_router and Riverpod already pull material_ui in, but the
// plan approves only Riverpod, go_router and flutter_rust_bridge as dependencies,
// so the app keeps the SDK's copy until the owner approves material_ui as a direct
// dependency. Moving is this one line (docs/plan-desktop.md, D3 notes).
// ignore: deprecated_member_use
// The core's RepeatMode is the one the app means.
export 'package:flutter/material.dart' hide RepeatMode;
