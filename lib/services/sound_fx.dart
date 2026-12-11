import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// The Borla sound palette. Every trip stage has its own tone so a user can
/// tell what happened without looking at the phone:
///
///  * accepted  – two-note marimba "got it"
///  * arrived   – doorbell triad (the truck is at your gate)
///  * pickedUp  – bin-lift thump + whoosh + double blip
///  * completed – rising celebration arpeggio
///
/// Files live in assets/sounds and were synthesised for Borla, so there are
/// no licensing strings attached. Copies are also in android res/raw as
/// borla_*.wav so the WMS/Cloud Function can use them as FCM sounds.
enum BorlaSound { accepted, arrived, pickedUp, completed, swish, clank, coin, tick, offer }

class SoundFx {
  SoundFx._();

  static final Map<BorlaSound, AudioPlayer> _players = {};
  static bool muted = false;

  static String _file(BorlaSound s) {
    switch (s) {
      case BorlaSound.accepted:
        return 'sounds/accepted.wav';
      case BorlaSound.arrived:
        return 'sounds/arrived.wav';
      case BorlaSound.pickedUp:
        return 'sounds/pickedup.wav';
      case BorlaSound.completed:
        return 'sounds/completed.wav';
      case BorlaSound.swish:
        return 'sounds/swish.wav';
      case BorlaSound.clank:
        return 'sounds/clank.wav';
      case BorlaSound.coin:
        return 'sounds/coin.wav';
      case BorlaSound.tick:
        return 'sounds/tick.wav';
      case BorlaSound.offer:
        return 'sounds/offer.wav';
    }
  }

  static Future<void> play(BorlaSound s, {double volume = 1.0}) async {
    if (muted) return;
    try {
      final p = _players.putIfAbsent(s, () => AudioPlayer());
      await p.stop();
      await p.play(AssetSource(_file(s)), volume: volume);
    } catch (_) {
      // Sound is a nice-to-have; never crash a trip over it.
    }
    switch (s) {
      case BorlaSound.arrived:
      case BorlaSound.completed:
        HapticFeedback.heavyImpact();
        break;
      case BorlaSound.accepted:
      case BorlaSound.pickedUp:
      case BorlaSound.coin:
        HapticFeedback.mediumImpact();
        break;
      default:
        HapticFeedback.selectionClick();
    }
  }

  /// Maps a ClientRequest `status` written by the BorlaWMS app to its tone.
  static BorlaSound? forStatus(String status) {
    switch (status) {
      case 'accepted':
        return BorlaSound.accepted;
      case 'arrived':
        return BorlaSound.arrived;
      case 'onride':
      case 'onjob':
      case 'pickedup':
        return BorlaSound.pickedUp;
      case 'ended':
        return BorlaSound.completed;
    }
    return null;
  }
}
