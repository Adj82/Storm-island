/// Quick chat for online matches: a few emotes and set lines, no free typing (so nothing to
/// moderate), shown as a bubble by the speaker's card for a few seconds.
library;

import 'package:flutter/material.dart';

import 'look.dart';

abstract final class QuickChat {
  /// Emotes, drawn as icons so they look the same on every device.
  static const emotes = <String, IconData>{
    'e:thumbs': Icons.thumb_up_alt_rounded,
    'e:laugh': Icons.sentiment_very_satisfied_rounded,
    'e:wow': Icons.sentiment_neutral_rounded,
    'e:sad': Icons.sentiment_dissatisfied_rounded,
    'e:fire': Icons.local_fire_department_rounded,
    'e:wave': Icons.waving_hand_rounded,
  };

  static const lines = <String, String>{
    'luck': 'Good luck!',
    'nice': 'Nice move!',
    'trade': 'Anyone want to trade?',
    'wood': 'I need Wood',
    'clay': 'I need Clay',
    'wheat': 'I need Wheat',
    'fish': 'I need Fish',
    'stone': 'I need Stone',
    'think': 'Thinking…',
    'thanks': 'Thanks!',
    'oops': 'Oops!',
    'sorry': 'Sorry!',
    'gg': 'Good game!',
  };

  /// How long a bubble stays up.
  static const shownFor = Duration(seconds: 5);

  /// A "id@time" entry split into its id and time; null when it is not one.
  static (String, int)? parse(String? said) {
    if (said == null) return null;
    final at = said.lastIndexOf('@');
    if (at <= 0) return null;
    final id = said.substring(0, at);
    final t = int.tryParse(said.substring(at + 1));
    if (t == null || (!emotes.containsKey(id) && !lines.containsKey(id))) return null;
    return (id, t);
  }
}

/// What a player said, as a speech bubble.
class ChatBubble extends StatelessWidget {
  const ChatBubble(this.id, {super.key, required this.colour});
  final String id;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    final icon = QuickChat.emotes[id];
    return Container(
      padding: EdgeInsets.symmetric(horizontal: icon != null ? 10 : 14, vertical: icon != null ? 6 : 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF4EBD6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colour, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: icon != null
          ? Icon(icon, size: 28, color: const Color(0xFF3A2A16))
          : Text(
              QuickChat.lines[id] ?? '',
              style: const TextStyle(color: Color(0xFF2A1E10), fontWeight: FontWeight.w700, fontSize: 14),
            ),
    );
  }
}

/// The picker: emotes in a row, then the lines.
class ChatPicker extends StatelessWidget {
  const ChatPicker({super.key, required this.onPick});
  final void Function(String id) onPick;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Say to the table',
              style: TextStyle(fontFamily: 'Cinzel', fontWeight: FontWeight.w700, fontSize: 18, color: Look.parchment),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final MapEntry(key: id, value: icon) in QuickChat.emotes.entries)
                  IconButton.filledTonal(
                    key: Key('say-$id'),
                    iconSize: 28,
                    onPressed: () => onPick(id),
                    icon: Icon(icon, color: Look.bronze),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final MapEntry(key: id, value: text) in QuickChat.lines.entries)
                  ActionChip(key: Key('say-$id'), label: Text(text), onPressed: () => onPick(id)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
