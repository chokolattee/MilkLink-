// Laboratory and pasteurization step rules. Same checks as backend
// validators/operationsValidators.js (labStep, pasteurizationStep); the backend re-checks.

/// One laboratory test row as typed by lab staff. Nothing is pre-filled.
class LabTestEntry {
  LabTestEntry({this.name = '', this.result, this.reference = ''});
  String name;
  String? result; // 'Passed' | 'Failed'
  String reference;

  Map<String, dynamic> toJson() => {
        'name': name.trim(),
        'result': result,
        if (reference.trim().isNotEmpty) 'reference': reference.trim(),
      };
}

/// Error for a lab step, or null when it can be saved.
String? labStepError(String? outcome, List<LabTestEntry> tests) {
  if (tests.isEmpty) return 'Record at least one laboratory test';
  for (var i = 0; i < tests.length; i++) {
    if (tests[i].name.trim().isEmpty) return 'Test ${i + 1}: enter the test name';
    if (tests[i].result == null) return 'Test ${i + 1}: choose Passed or Failed';
  }
  if (outcome == null) return 'Choose the batch result';
  if (outcome == 'Passed' && tests.any((t) => t.result != 'Passed')) return 'The batch can pass only when every test passed';
  if (outcome == 'Failed' && tests.every((t) => t.result == 'Passed')) return 'Mark the failed test before failing the batch';
  return null;
}

/// Error for a pasteurization step, or null when it can be saved.
String? pasteurizationError(String? outcome, {required String machine, required String temperature, required String hold}) {
  if (outcome == null) return 'Choose the outcome';
  if (outcome != 'Completed') return null;
  if (machine.trim().isEmpty) return 'Enter the pasteurizer used';
  final t = double.tryParse(temperature.trim());
  if (t == null || t < 0 || t > 120) return 'Enter the recorded temperature (°C)';
  final h = double.tryParse(hold.trim());
  if (h == null || h < 0 || h > 600) return 'Enter the recorded holding time (minutes)';
  return null;
}

/// Short summary of a stored lab step's tests, e.g. "Bacterial count: Passed".
String labTestsSummary(dynamic step) {
  final tests = step is Map ? step['tests'] : null;
  if (tests is! List || tests.isEmpty) return '';
  return tests.whereType<Map>().map((t) => '${t['name']}: ${t['result']}${t['reference'] != null ? ' (${t['reference']})' : ''}').join('; ');
}

/// Short summary of a stored pasteurization record.
String pasteurizationSummary(dynamic step) {
  if (step is! Map) return '';
  final p = step['parameters'] is Map ? step['parameters'] as Map : const {};
  return [
    if (step['machine'] != null) 'Machine ${step['machine']}',
    if (p['temperatureC'] != null) '${p['temperatureC']} °C',
    if (p['holdMinutes'] != null) '${p['holdMinutes']} min',
  ].join(' · ');
}
