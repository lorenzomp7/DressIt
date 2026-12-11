import 'package:flutter/material.dart';

import '../app.dart';
import '../storage/local_looks_repository.dart';
import '../storage/local_wardrobe_repository.dart';

/// Quanto resta aperta la SnackBar «Annulla» dopo un'eliminazione.
const undoSnackBarDuration = Duration(seconds: 5);

/// «Capo eliminato» con «Annulla» per un capo tolto con [LocalWardrobeRepository.removeItem].
/// [onRestored] serve a chi mostra l'elenco per rileggerlo dopo il ripristino.
Future<void> showItemDeletedSnackBar(BuildContext context, DeletedItem deleted, {VoidCallback? onRestored}) {
  final repository = WardrobeScope.of(context);
  return showUndoSnackBar(
    context,
    message: 'Capo eliminato',
    restore: () => repository.restoreItem(deleted),
    purge: () => repository.purgeDeleted(deleted),
    onRestored: onRestored,
  );
}

/// «Look eliminato» con «Annulla» per un look tolto con [LocalLooksRepository.removeLook].
Future<void> showLookDeletedSnackBar(BuildContext context, DeletedLook deleted, {VoidCallback? onRestored}) {
  final looks = ServicesScope.of(context).looks;
  return showUndoSnackBar(
    context,
    message: 'Look eliminato',
    restore: () => looks.restoreLook(deleted),
    purge: () async {},
    onRestored: onRestored,
  );
}

/// Dopo un'eliminazione già fatta mostra [message] con l'azione «Annulla» al posto di un dialogo «Sei sicuro?».
/// Alla chiusura: se si è toccato «Annulla» chiama [restore] (e [onRestored] se è andato a buon fine, altrimenti
/// scrive «Ripristino non riuscito.»); in ogni altro caso (tempo scaduto, SnackBar chiusa da un'altra,
/// scorrimento) chiama [purge], che rende l'eliminazione definitiva. Una nuova eliminazione chiude la SnackBar
/// precedente: la prima diventa definitiva e ha un solo «Annulla» attivo alla volta.
/// Con la navigazione assistita (TalkBack) la SnackBar non si chiude da sola: resta finché non la si chiude
/// o non ne arriva un'altra.
/// Il messenger si prende prima di qualsiasi attesa: la schermata che ha eliminato può essere già chiusa.
Future<void> showUndoSnackBar(
  BuildContext context, {
  required String message,
  required Future<bool> Function() restore,
  required Future<void> Function() purge,
  VoidCallback? onRestored,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final persist = MediaQuery.maybeAccessibleNavigationOf(context) ?? false;
  messenger.removeCurrentSnackBar();
  final controller = messenger.showSnackBar(SnackBar(
    content: Text(message),
    duration: undoSnackBarDuration,
    persist: persist,
    action: SnackBarAction(label: 'Annulla', onPressed: () {}),
  ));
  final reason = await controller.closed;
  if (reason == SnackBarClosedReason.action) {
    var restored = false;
    try {
      restored = await restore();
    } catch (_) {
      restored = false;
    }
    if (restored) {
      onRestored?.call();
    } else if (messenger.mounted) {
      messenger.showSnackBar(const SnackBar(content: Text('Ripristino non riuscito.')));
    }
  } else {
    try {
      await purge();
    } catch (_) {}
  }
}
