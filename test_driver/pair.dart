import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';

import '../test/support/exchange.dart';

Future<void> main() async {
  final drivers = <FlutterDriver>[];
  driverLog = (_, _) {};
  try {
    for (final side in ['sender', 'recipient']) {
      final address = Uri.parse(
        File('.dart_tool/$side.vm').readAsStringSync().trim(),
      );
      if (address.scheme != 'ws' ||
          !['127.0.0.1', '::1', 'localhost'].contains(address.host)) {
        throw StateError('Only local Flutter connections are allowed');
      }
      drivers.add(
        await FlutterDriver.connect(
          dartVmServiceUrl: address.toString(),
          logCommunicationToFile: false,
        ).timeout(const Duration(seconds: 30)),
      );
    }
    await exchange(
      drivers.first.requestData,
      drivers.last.requestData,
    ).timeout(const Duration(seconds: 30));
    stdout.writeln('Encrypted test exchange passed.');
  } catch (_) {
    stderr.writeln(
      'Exchange failed. Restart both test apps on separate devices and retry.',
    );
    exitCode = 1;
  } finally {
    for (final driver in drivers) {
      await driver.close();
    }
  }
  // A timed-out FlutterDriver.connect can keep retrying in the background.
  if (exitCode != 0) exit(exitCode);
}
