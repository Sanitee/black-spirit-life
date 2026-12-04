import 'dart:convert';

import 'fish_game_pins.dart';

const fishGamePinMessagePrefix = 'bsl:game-pins:';

/// The host checks the active local page before passing messages here.
class FishGamePinBridge {
  FishGamePinBridge(this.pins);
  final FishGamePins pins;

  Future<Map<String, dynamic>?> handle(Object? message) async {
    if (message is! String ||
        !message.startsWith(fishGamePinMessagePrefix) ||
        message.length > 4096) {
      return null;
    }
    Map<String, dynamic> request;
    try {
      final value = jsonDecode(
        message.substring(fishGamePinMessagePrefix.length),
      );
      if (value is! Map<String, dynamic>) return null;
      request = value;
    } on FormatException {
      return null;
    }
    final id = request['requestId'];
    if (id is! String || !RegExp(r'^[a-zA-Z0-9-]{1,64}$').hasMatch(id)) {
      return null;
    }
    const allowed = {
      'requestId',
      'action',
      'rgb',
      'maskRevision',
      'accountId',
      'revision',
      'slotId',
      'name',
      'applyMode',
      'chooseAccount',
    };
    if (request.keys.any((key) => !allowed.contains(key))) {
      return {
        'requestId': id,
        'ok': false,
        'code': 'request',
        'error': 'This pin action is not available.',
      };
    }
    try {
      return {
        'requestId': id,
        'ok': true,
        'result': await pins.handle(request),
      };
    } on FishGamePinException catch (error) {
      return {
        'requestId': id,
        'ok': false,
        'code': error.code,
        'error': error.message,
      };
    } on Object {
      return {
        'requestId': id,
        'ok': false,
        'code': 'failed',
        'error': 'Could not finish this pin action. Try again.',
      };
    }
  }
}
