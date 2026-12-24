// Browser printing of a batch QR label. Uses the Dart SDK's js_interop (no
// extra package). Non-web builds (unit tests on the VM) get the stub, which
// reports that printing is unavailable.
export 'label_print_stub.dart' if (dart.library.js_interop) 'label_print_web.dart';
