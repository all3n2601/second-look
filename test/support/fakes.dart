import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:mocktail/mocktail.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/features/scan/camera_gateway.dart';

/// Camera double: [initResult] false simulates denied permission / no camera.
class FakeCameraGateway implements CameraGateway {
  FakeCameraGateway({
    this.initResult = true,
    this.captureThrows = false,
    this.onInit,
  });

  final bool initResult;

  /// Overrides [initResult] per call (1-based call number), e.g. to hold an
  /// init open with a Completer.
  final Future<bool> Function(int call)? onInit;

  /// Makes [capture] fail, as when the camera was taken away mid-scan.
  final bool captureThrows;
  int inits = 0;
  int captures = 0;
  int disposals = 0;

  @override
  Future<bool> init() async {
    inits++;
    final hook = onInit;
    return hook != null ? hook(inits) : initResult;
  }

  @override
  Widget preview() => const SizedBox.expand(key: ValueKey('fake-preview'));

  @override
  Future<Uint8List> capture() async {
    captures++;
    if (captureThrows) throw StateError('capture failed');
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  void dispose() => disposals++;
}

/// [ScanApi] whose outcome is completed by the test.
class FakeScanApi extends Fake implements ScanApi {
  final Completer<ScanOutcome> completer = Completer<ScanOutcome>();
  int calls = 0;

  @override
  Future<ScanOutcome> identify(Uint8List jpegBytes) {
    calls++;
    return completer.future;
  }
}

RuleBook loadRuleBook() =>
    RuleBook.fromJson(File('assets/disposal_rules.json').readAsStringSync());

const batteryScan = ScanResult(
  itemName: 'Lithium-ion battery',
  kind: ItemKind.hazardous,
  categoryId: 'battery_lithium',
  confidence: 0.92,
  condition: Condition.na,
  daysLeft: null,
  reusable: false,
);

const bananaScan = ScanResult(
  itemName: 'Bananas',
  kind: ItemKind.food,
  categoryId: 'food_scraps',
  confidence: 0.88,
  condition: Condition.good,
  daysLeft: 2,
  reusable: false,
);
