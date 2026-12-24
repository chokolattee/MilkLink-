import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// A browser window opened for a printable label.
class LabelWindow {
  LabelWindow._(this._win);
  final JSObject _win;

  /// Writes [html] into the window; the page prints itself once loaded (body onload).
  void write(String html) {
    final doc = _win.getProperty<JSObject>('document'.toJS);
    doc.callMethod<JSAny?>('open'.toJS);
    doc.callMethod<JSAny?>('write'.toJS, html.toJS);
    doc.callMethod<JSAny?>('close'.toJS);
  }

  void close() => _win.callMethod<JSAny?>('close'.toJS);
}

/// Opens an empty window. Call this synchronously from the click handler,
/// before any await: browsers block pop-ups opened later. Returns null when
/// the browser blocked it.
LabelWindow? openLabelWindow() {
  final win = globalContext.callMethod<JSObject?>('open'.toJS, ''.toJS, '_blank'.toJS);
  return win == null ? null : LabelWindow._(win);
}
