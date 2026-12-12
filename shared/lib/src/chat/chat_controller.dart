import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../util/common.dart';
import 'milklink_mascot.dart';

/// Preferred response/UI language for the MilkLink assistant.
enum ChatLanguage { auto, en, tl }

/// One message in the assistant conversation.
class ChatMessage {
  const ChatMessage({required this.fromUser, required this.text, this.failed = false});
  final bool fromUser;
  final String text;

  /// A reply that could not be fetched (shown with a retry option).
  final bool failed;
}

/// Conversation state for the MilkLink assistant, shared by the website and
/// the mobile app. History lives only in memory for the current session; the
/// backend (POST /chat) keeps no log and holds the Gemini key.
class ChatController extends ChangeNotifier {
  ChatController({required this.api});
  final ApiClient api;

  static const maxMessageLength = 1000;

  /// History turns sent with each question (the backend accepts at most 24).
  static const _historyTurns = 12;

  final List<ChatMessage> messages = [];
  Map<String, List<String>> suggestionsByLanguage = const {
    'en': [
      'How do I apply to become a milk donor?',
      'Who can donate breast milk?',
      'How can my family request donor milk?',
      'Are there upcoming events?',
      'How do I contact the milk bank?',
    ],
    'tl': [
      'Paano mag-apply bilang milk donor?',
      'Sino-sino ang maaaring mag-donate ng breast milk?',
      'Paano makakapag-request ng donor milk ang aming pamilya?',
      'May mga parating na event ba?',
      'Paano makipag-ugnayan sa milk bank?',
    ],
  };
  List<String> get suggestions =>
      language == ChatLanguage.tl ? (suggestionsByLanguage['tl'] ?? const []) : (suggestionsByLanguage['en'] ?? const []);

  ChatLanguage language = ChatLanguage.auto;
  bool sending = false;
  bool userTyping = false;
  bool _justAnswered = false;
  bool? available;
  String? _lastQuestion;
  bool _disposed = false;

  MascotMood get mascotMood {
    if (sending) return MascotMood.thinking;
    if (messages.isNotEmpty && messages.last.failed) return MascotMood.concerned;
    if (userTyping) return MascotMood.listening;
    if (_justAnswered) return MascotMood.happy;
    return MascotMood.idle;
  }

  void setLanguage(ChatLanguage value) {
    if (language == value) return;
    language = value;
    _notify();
  }

  void setUserTyping(bool value) {
    if (userTyping == value) return;
    userTyping = value;
    _notify();
  }

  /// Loads availability and suggested questions once.
  Future<void> init() async {
    if (available != null) return;
    try {
      final r = await api.get('/chat', auth: false);
      final d = r.data is Map ? r.data as Map : const {};
      available = d['available'] == true;
      final byLang = d['suggestionsByLanguage'];
      if (byLang is Map) {
        final next = <String, List<String>>{};
        for (final key in ['en', 'tl']) {
          final list = ((byLang[key] as List?) ?? const []).map((e) => '$e').where((e) => e.isNotEmpty).toList();
          if (list.isNotEmpty) next[key] = list;
        }
        if (next.isNotEmpty) {
          suggestionsByLanguage = {
            'en': next['en'] ?? suggestionsByLanguage['en']!,
            'tl': next['tl'] ?? suggestionsByLanguage['tl']!,
          };
        }
      } else {
        final s = ((d['suggestions'] as List?) ?? const []).map((e) => '$e').where((e) => e.isNotEmpty).toList();
        if (s.isNotEmpty) {
          suggestionsByLanguage = {'en': s, 'tl': suggestionsByLanguage['tl']!};
        }
      }
    } catch (_) {
      // Unknown: let the user try; a send error explains the problem.
      available = true;
    }
    _notify();
  }

  /// Sends [text]. Errors become a failed assistant message with retry.
  Future<void> send(String text) async {
    final q = text.trim();
    if (q.isEmpty || sending) return;
    final clipped = q.length > maxMessageLength ? q.substring(0, maxMessageLength) : q;
    final history = [
      for (final m in messages.where((m) => !m.failed)) {'role': m.fromUser ? 'user' : 'model', 'text': m.text},
    ];
    final recent = history.length > _historyTurns * 2 ? history.sublist(history.length - _historyTurns * 2) : history;
    messages.add(ChatMessage(fromUser: true, text: clipped));
    _lastQuestion = clipped;
    userTyping = false;
    _justAnswered = false;
    sending = true;
    _notify();
    try {
      final r = await api.post('/chat', auth: false, body: {
        'message': clipped,
        'history': recent,
        'language': language.name,
      });
      final d = r.data is Map ? r.data as Map : const {};
      final reply = '${d['reply'] ?? ''}'.trim();
      messages.add(ChatMessage(
        fromUser: false,
        text: reply.isEmpty ? (language == ChatLanguage.tl ? 'Paumanhin, hindi ko masagot iyan.' : 'Sorry, I could not answer that.') : reply,
      ));
      _justAnswered = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (!_disposed && _justAnswered) {
          _justAnswered = false;
          _notify();
        }
      });
    } catch (e) {
      messages.add(ChatMessage(fromUser: false, text: errorText(e), failed: true));
    } finally {
      sending = false;
      _notify();
    }
  }

  /// Sends the last question again after a failure.
  Future<void> retry() async {
    final q = _lastQuestion;
    if (q == null || sending) return;
    // Drop the failed reply and the question; send() adds the question again.
    if (messages.isNotEmpty && messages.last.failed) messages.removeLast();
    if (messages.isNotEmpty && messages.last.fromUser) messages.removeLast();
    await send(q);
  }

  void clear() {
    messages.clear();
    _lastQuestion = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
