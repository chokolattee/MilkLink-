/// Printing needs a browser; outside one no window can be opened.
class LabelWindow {
  void write(String html) {}
  void close() {}
}

LabelWindow? openLabelWindow() => null;
