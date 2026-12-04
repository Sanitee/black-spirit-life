import 'dart:convert';
import 'dart:io';

import 'src/item_icon_verifier.dart';

void main(List<String> args) {
  final verifier = ItemIconVerifier(
    args.isEmpty ? Directory.current.path : args.first,
  );
  try {
    verifier.verify();
  } catch (error) {
    verifier.issues.add('Icon verification could not finish: $error');
  }
  final report = {
    'passed': verifier.issues.isEmpty,
    'counts': verifier.counts,
    'issues': verifier.issues,
  };
  if (args.length > 1) {
    File(
      args[1],
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
  }
  stdout.writeln(
    jsonEncode({
      ...report,
      'issues': verifier.issues.take(20).toList(),
      'issueCount': verifier.issues.length,
    }),
  );
  if (verifier.issues.isNotEmpty) exitCode = 1;
}
