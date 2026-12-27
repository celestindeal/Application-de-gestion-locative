import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../data/providers.dart';
import '../models/project_note.dart';

/// Pièce choisie, pas encore enregistrée sur l'appareil.
typedef NewNoteFile = ({NoteFile file, Uint8List bytes});

const _maxFileSize = 20 * 1024 * 1024;

/// Choisit une photo (appareil photo ou photothèque sur iPhone) ou un PDF.
Future<NewNoteFile?> pickNoteFile(BuildContext context) async {
  final picked = await FileIO.pickFile();
  if (picked == null) return null;
  if (picked.bytes.length > _maxFileSize) {
    if (context.mounted) {
      showMessage(context, 'Fichier trop lourd (20 Mo au plus)', error: true);
    }
    return null;
  }
  return (
    file: NoteFile(
      id: const Uuid().v4(),
      fileName: picked.name,
      mimeType: picked.mimeType,
    ),
    bytes: picked.bytes,
  );
}

/// Contenu d'une pièce : cet appareil, sinon le serveur.
Future<Uint8List> readNoteFile(WidgetRef ref, NoteFile f) async => ref
    .read(fileStoreProvider)
    .read(f.id, await fileRemoteOf(ref.read(syncConfigRepositoryProvider)));

/// Pièces d'une note : vignettes des photos, noms des documents. Un clic
/// ouvre la pièce.
class NoteFiles extends ConsumerWidget {
  const NoteFiles({
    super.key,
    this.files = const [],
    this.added = const [],
    this.onRemove,
  });
  final List<NoteFile> files;

  /// Pièces pas encore enregistrées.
  final List<NewNoteFile> added;

  /// Présent : chaque pièce peut être retirée.
  final ValueChanged<NoteFile>? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget item(NoteFile f, Uint8List? bytes) => _FileTile(
      key: ValueKey(f.id),
      file: f,
      bytes: bytes,
      onRemove: onRemove == null ? null : () => onRemove!(f),
    );
    return Wrap(
      spacing: AppSpace.s,
      runSpacing: AppSpace.s,
      children: [
        for (final f in files) item(f, null),
        for (final a in added) item(a.file, a.bytes),
      ],
    );
  }
}

class _FileTile extends ConsumerStatefulWidget {
  const _FileTile({super.key, required this.file, this.bytes, this.onRemove});
  final NoteFile file;
  final Uint8List? bytes;
  final VoidCallback? onRemove;

  @override
  ConsumerState<_FileTile> createState() => _FileTileState();
}

class _FileTileState extends ConsumerState<_FileTile> {
  late final Future<Uint8List> _content = widget.bytes != null
      ? Future.value(widget.bytes)
      : readNoteFile(ref, widget.file);

  void _open() {
    // L'onglet s'ouvre pendant le clic ; une erreur s'affiche ici.
    FileIO.openInNewTab(_content, widget.file.mimeType);
    _content.then(
      (_) {},
      onError: (Object e) {
        if (mounted) showMessage(context, '$e', error: true);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.file;
    final Widget view = f.isImage
        ? Tooltip(
            message: f.fileName,
            child: InkWell(
              onTap: _open,
              borderRadius: BorderRadius.circular(AppSize.radius),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppSize.radius),
                child: SizedBox.square(
                  dimension: AppSize.thumbnail,
                  child: FutureBuilder(
                    future: _content,
                    builder: (context, s) => s.hasData
                        ? Image.memory(
                            s.data!,
                            fit: BoxFit.cover,
                            // Une photo entière pèse lourd en mémoire.
                            cacheWidth: AppSize.thumbnail.round() * 3,
                            semanticLabel: 'Photo ${f.fileName}',
                            errorBuilder: (_, _, _) =>
                                const _Missing(AppIcons.document),
                          )
                        : _Missing(
                            s.hasError ? AppIcons.cloudOff : AppIcons.photo,
                          ),
                  ),
                ),
              ),
            ),
          )
        : OutlinedButton.icon(
            onPressed: _open,
            icon: const Icon(AppIcons.document),
            label: Text(f.fileName, overflow: TextOverflow.ellipsis),
          );
    if (widget.onRemove == null) return view;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: view),
        IconButton(
          tooltip: 'Retirer ${f.fileName}',
          onPressed: widget.onRemove,
          icon: const Icon(AppIcons.close),
        ),
      ],
    );
  }
}

/// Photo en attente, ou absente de cet appareil.
class _Missing extends StatelessWidget {
  const _Missing(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.hover,
    child: Center(child: Icon(icon)),
  );
}
