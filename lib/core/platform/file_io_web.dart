import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

@JS('lireDocument')
external JSPromise<JSString> _readDocument(JSUint8Array bytes, String type);

/// Une copie est transmise : PDF.js vide le tableau qu'il reçoit.
Future<String> readText(Uint8List bytes, String mimeType) async =>
    (await _readDocument(
      Uint8List.fromList(bytes).toJS,
      mimeType,
    ).toDart).toDart;

web.Blob _blob(Uint8List bytes, String mimeType) =>
    web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));

bool get _isTouchDevice => web.window.navigator.maxTouchPoints > 0;

Future<void> saveOrShare(
  Uint8List bytes,
  String filename,
  String mimeType,
) async {
  if (_isTouchDevice) {
    final file = web.File(
      [bytes.toJS].toJS,
      filename,
      web.FilePropertyBag(type: mimeType),
    );
    final data = web.ShareData(files: [file].toJS);
    try {
      if (web.window.navigator.canShare(data)) {
        await web.window.navigator.share(data).toDart;
        return;
      }
    } catch (e) {
      // Partage annulé par l'utilisateur : rien à faire.
      if (e.toString().contains('AbortError')) return;
      // Sinon (partage non autorisé…) on se rabat sur le téléchargement.
    }
  }
  _download(bytes, filename, mimeType);
}

void _download(Uint8List bytes, String filename, String mimeType) {
  final url = web.URL.createObjectURL(_blob(bytes, mimeType));
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = filename
    ..style.display = 'none';
  web.document.body!.append(anchor);
  anchor.click();
  anchor.remove();
  Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
}

void openUrl(String url) {
  // Téléphone et e-mail : ouverts dans l'onglet courant (l'app concernée
  // prend la main), sans laisser d'onglet vide.
  if (RegExp(r'^(tel|mailto):').hasMatch(url)) {
    web.window.location.href = url;
    return;
  }
  web.window.open(url.startsWith('http') ? url : 'https://$url', '_blank');
}

void openInNewTab(Future<Uint8List> bytes, String mimeType) {
  // Ouverture synchrone pendant le clic, puis chargement du contenu.
  final tab = web.window.open('', '_blank');
  bytes.then((b) {
    final url = web.URL.createObjectURL(_blob(b, mimeType));
    if (tab != null) {
      tab.location.href = url;
    } else {
      web.window.location.href = url;
    }
  });
}

Future<String?> pickTextFile({String accept = '.json'}) async {
  final file = await _pick(accept);
  return file == null ? null : (await file.text().toDart).toDart;
}

Future<({String name, String mimeType, Uint8List bytes})?> pickFile({
  required String accept,
}) async {
  final file = await _pick(accept);
  if (file == null) return null;
  final buffer = await file.arrayBuffer().toDart;
  return (
    name: file.name,
    mimeType: file.type,
    bytes: buffer.toDart.asUint8List(),
  );
}

Future<web.File?> _pick(String accept) {
  final completer = Completer<web.File?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept;
  void done(web.File? file) {
    if (!completer.isCompleted) completer.complete(file);
  }

  input.addEventListener(
    'change',
    ((web.Event _) => done(input.files?.item(0))).toJS,
  );
  input.addEventListener('cancel', ((web.Event _) => done(null)).toJS);
  input.click();
  return completer.future;
}
