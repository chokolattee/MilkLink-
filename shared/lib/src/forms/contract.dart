import 'dart:convert';

import 'package:flutter/services.dart';

/// Form language. Every label has an English and a Tagalog version.
enum Lang { en, tl }

class Bilingual {
  const Bilingual(this.en, this.tl);
  final String en;
  final String tl;
  /// Forms always show both languages (the [l] argument is kept for API
  /// compatibility; the chosen language is still submitted for the PDF).
  /// Short text: "English / Tagalog". Long text: English line, Tagalog underneath.
  String of(Lang l) => both;

  String get both {
    if (tl.isEmpty || en == tl) return en;
    if (en.isEmpty) return tl;
    return (en.length + tl.length > 70) ? '$en\n$tl' : '$en / $tl';
  }

  /// Single-language text, for places that must not be bilingual.
  String only(Lang l) => l == Lang.en ? en : tl;

  factory Bilingual.fromJson(Map<String, dynamic>? j) => Bilingual(j?['en']?.toString() ?? '', j?['tl']?.toString() ?? '');
}

class QOption {
  QOption(this.value, this.label);
  final String value;
  final Bilingual label;
}

class Question {
  Question({
    required this.id,
    required this.type,
    required this.label,
    required this.options,
    required this.required,
    this.otherOption,
    this.exclusiveOption,
    this.showIfQuestion,
    this.showIfEquals,
    this.hint,
  });

  /// Optional note shown under the question (e.g. "Select all that apply.").
  final Bilingual? hint;

  /// The selected options of a multiSelect answer. A single string (an answer
  /// saved before the question allowed several) counts as one selection.
  static List<String> selections(dynamic value) {
    if (value is List) return value.map((e) => e.toString()).toList();
    if (value is String && value.isNotEmpty) return [value];
    return const [];
  }

  final String id;
  final String type; // yesNo | text | select | multiSelect
  final Bilingual label;
  final List<QOption> options;
  final bool required;
  final String? otherOption;
  final String? exclusiveOption;
  final String? showIfQuestion;
  final dynamic showIfEquals;

  bool isShown(Map<String, dynamic> answers) => showIfQuestion == null || answers[showIfQuestion] == showIfEquals;

  factory Question.fromJson(Map<String, dynamic> j) {
    final showIf = j['showIf'] as Map<String, dynamic>?;
    return Question(
      id: j['id'] as String,
      type: j['type'] as String,
      label: Bilingual(j['en'] as String, j['tl'] as String),
      options: ((j['options'] as List?) ?? const [])
          .map((o) => QOption(o['value'] as String, Bilingual(o['en'] as String, o['tl'] as String)))
          .toList(),
      required: j['required'] != false,
      otherOption: j['otherOption'] as String?,
      exclusiveOption: j['exclusiveOption'] as String?,
      showIfQuestion: showIf?['questionId'] as String?,
      showIfEquals: showIf?['equals'],
      hint: j['hint'] == null ? null : Bilingual.fromJson(j['hint'] as Map<String, dynamic>),
    );
  }
}

class QSection {
  QSection(this.id, this.title, this.description, this.questions);
  final String id;
  final Bilingual title;
  final Bilingual? description;
  final List<Question> questions;
}

class ConsentStatement {
  ConsentStatement(this.id, this.text);
  final String id;
  final Bilingual text;
}

/// Questionnaire loaded from shared/contracts/*-application.json, the same
/// file the backend validates against.
class ApplicationContract {
  ApplicationContract(this.consentVersion, this.sections, this.consentTitle, this.consent);

  final String consentVersion;
  final List<QSection> sections;
  final Bilingual consentTitle;
  final List<ConsentStatement> consent;

  QSection section(String id) => sections.firstWhere((s) => s.id == id);

  static final Map<String, ApplicationContract> _cache = {};

  /// kind: 'donor' or 'recipient'.
  static Future<ApplicationContract> load(String kind) async {
    if (_cache.containsKey(kind)) return _cache[kind]!;
    final raw = await rootBundle.loadString('packages/milklink_shared/contracts/$kind-application.json');
    final c = parse(jsonDecode(raw) as Map<String, dynamic>);
    return _cache[kind] = c;
  }

  static ApplicationContract parse(Map<String, dynamic> j) {
    final consent = j['consent'] as Map<String, dynamic>;
    return ApplicationContract(
      j['consentVersion'] as String,
      (j['sections'] as List)
          .map((s) => QSection(
                s['id'] as String,
                Bilingual.fromJson(s['title'] as Map<String, dynamic>),
                s['description'] == null ? null : Bilingual.fromJson(s['description'] as Map<String, dynamic>),
                (s['questions'] as List).map((q) => Question.fromJson(q as Map<String, dynamic>)).toList(),
              ))
          .toList(),
      Bilingual.fromJson(consent['title'] as Map<String, dynamic>),
      (consent['statements'] as List)
          .map((s) => ConsentStatement(s['id'] as String, Bilingual(s['en'] as String, s['tl'] as String)))
          .toList(),
    );
  }

  /// Bilingual display of a stored answer (used on review screens).
  static String formatAnswer(Question q, dynamic value, Map<String, dynamic> answers, Lang lang) {
    if (value == null) return lang == Lang.en ? 'Not applicable' : 'Hindi naaangkop';
    String label(String v) {
      final matches = q.options.where((o) => o.value == v);
      // A formatted answer is in one language, like Yes/No above.
      final text = matches.isEmpty ? v : matches.first.label.only(lang);
      final other = answers['${q.id}Other'];
      return v == q.otherOption && other != null ? '$text: $other' : text;
    }

    switch (q.type) {
      case 'yesNo':
        return value == true ? (lang == Lang.en ? 'Yes' : 'Oo') : (lang == Lang.en ? 'No' : 'Hindi');
      case 'select':
        return label(value.toString());
      case 'multiSelect':
        // Applications saved before a question became multi-select hold one string.
        return (value is List ? value : [value]).map((v) => label(v.toString())).join('; ');
      default:
        return value.toString();
    }
  }
}
