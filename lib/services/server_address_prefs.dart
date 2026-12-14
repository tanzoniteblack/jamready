import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The scoreboard server address, shared by the Jam Timer and JamBox setup
/// screens so an edit on one shows up on the other.
class ServerAddressPrefs {
  static const hostKey = 'server_host';
  static const portKey = 'server_port';

  /// Fills [host] and [port] with the saved address, then saves every later
  /// edit to them, so the address persists even if no game is started.
  static Future<void> bind(
    TextEditingController host,
    TextEditingController port,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    host.text = prefs.getString(hostKey) ?? '10.0.2.2';
    port.text = prefs.getString(portKey) ?? '8000';
    host.addListener(() => prefs.setString(hostKey, host.text.trim()));
    port.addListener(() => prefs.setString(portKey, port.text.trim()));
  }
}
