import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tailoring_system/core/document_printing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Arabic font load can retry after an asset failure', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var attempts = 0;
    final fontBytes = await File('assets/fonts/Tahoma.ttf').readAsBytes();
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      attempts++;
      if (attempts == 1) return null;
      return ByteData.sublistView(fontBytes);
    });
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));

    await expectLater(DocumentPrintSupport.loadArabicFont(), throwsA(anything));
    final font = await DocumentPrintSupport.loadArabicFont();
    expect(await DocumentPrintSupport.loadArabicFont(), same(font));
    expect(attempts, 2);
  });
}
