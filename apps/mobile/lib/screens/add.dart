import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import '../app.dart';
import '../feedback.dart';
import '../ids.dart';
import '../item_description.dart';
import '../models.dart';
import '../photo_metadata.dart';
import '../photo_quality.dart';
import '../reduced_motion.dart';
import '../storage/photo_files.dart' as photo_files;
import '../storage/local_wardrobe_repository.dart' show DeletedItem;
import '../stylist/warmth_defaults.dart';
import 'item.dart';
import 'undo_snackbar.dart';

/// I tre passi di «Aggiungi capi»: scegli le foto, compila i dati, fatto.
enum _Step { photo, review, done }

enum _Status { queued, analyzing, done }

enum _PhotoDecision { retry, discard, useAnyway }

/// Una foto scelta e il suo colore segnaposto calcolato sul telefono (null se non decodificabile).
typedef _Photo = ({Uint8List bytes, int? dominantColor});

List<String> _splitList(String v) => v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

/// Il capo vuoto da compilare, solo in memoria: finisce nel database quando l'utente preme «Salva».
Item _blankItem({int? dominantColor}) => Item(
      id: newId(),
      imageUrl: '',
      name: '',
      category: 'top',
      subcategory: '',
      colors: const [],
      pattern: '',
      material: '',
      seasons: const [],
      formality: 'casual',
      warmth: 3,
      tags: const [],
      description: '',
      lastWornAt: null,
      createdAt: DateTime.now().toUtc().toIso8601String(),
      dominantColor: dominantColor,
    );

class _Upload {
  _Upload(this.key, this.bytes, this.dominantColor);
  final int key;
  final Uint8List bytes;

  /// Il colore segnaposto della foto: passa al capo.
  final int? dominantColor;
  _Status status = _Status.queued;
  Item? item;

  /// Il capo è stato salvato nell'armadio.
  bool confirmed = false;

  /// Foto scartata dall'utente: non si scrive nulla.
  bool discarded = false;

  /// Il capo non c'è più nell'armadio (eliminato dalla sua scheda): la riga resta, ma non si apre.
  bool removed = false;
}

/// Scegli le foto da caricare: la fotocamera o la galleria. Nei test si sostituisce.
typedef PhotoSource = Future<List<Uint8List>> Function({required bool camera});

/// Controllo della qualità di una foto sul telefono. Nei test si sostituisce.
typedef PhotoQualityCheck = Future<PhotoQualityResult> Function(Uint8List bytes);

/// Scrive la foto già ripulita nella cartella delle foto e restituisce il percorso. Nei test si sostituisce.
typedef PhotoSaver = Future<String> Function(Uint8List jpeg, {required String id});

const _unreadablePhoto ='Foto non leggibile: scegline un\'altra.';

/// Su Android usa il selettore di foto di sistema (photo picker), che non chiede permessi di accesso ai file.
/// Si imposta una volta sola, e solo se il plugin attivo è quello Android.
void enableAndroidPhotoPicker() {
  final platform = ImagePickerPlatform.instance;
  if (platform is ImagePickerAndroid && !platform.useAndroidPhotoPicker) {
    platform.useAndroidPhotoPicker = true;
  }
}

/// Foto ripulite sul telefono ([cleanPhoto]): rotazione applicata, niente EXIF né posizione, lato lungo
/// al massimo 1600 px, JPEG 85 %. Il plugin non ridimensiona (imageQuality 95); il file temporaneo di
/// image_picker si cancella dopo la lettura. Una foto non leggibile lancia [PhotoFormatException].
Future<List<Uint8List>> pickPhotos({required bool camera}) async {
  enableAndroidPhotoPicker();
  final picker = ImagePicker();
  try {
    final List<XFile> files;
    if (camera) {
      final f = await picker.pickImage(source: ImageSource.camera, imageQuality: 95);
      files = f == null ? const [] : [f];
    } else {
      files = await picker.pickMultiImage(imageQuality: 95);
    }
    return await cleanPickedFiles(files);
  } finally {
    // Il plugin lascia in cache anche gli originali con EXIF e GPS: si cancellano sempre, errori compresi.
    await photo_files.cleanPickerCache();
  }
}

/// Ripulisce le foto scelte e cancella SEMPRE tutti i file temporanei della selezione (contengono il GPS),
/// anche se una foto non è leggibile e [PhotoFormatException] interrompe il ciclo.
Future<List<Uint8List>> cleanPickedFiles(List<XFile> files) async {
  final photos = <Uint8List>[];
  try {
    for (final f in files) {
      photos.add(await cleanPhotoInBackground(await f.readAsBytes()));
    }
  } finally {
    for (final f in files) {
      try {
        await File(f.path).delete();
      } catch (_) {
        // Il file temporaneo può essere già stato rimosso: nessun problema.
      }
    }
  }
  return photos;
}

/// «Aggiungi capi» in tre passi: Foto, Controlla (un capo alla volta), Fatto. Il capo entra nell'armadio
/// solo con «Salva»: la foto va nella cartella delle foto e i dati nel database del telefono.
class AddScreen extends StatefulWidget {
  const AddScreen({
    super.key,
    this.photos = pickPhotos,
    this.checkQuality = analyzePhotoQuality,
    this.savePhoto = photo_files.savePhoto,
    this.onOpenWardrobe,
  });
  final PhotoSource photos;
  final PhotoQualityCheck checkQuality;

  /// Scrive la foto del capo sul telefono. Nei test si sostituisce.
  final PhotoSaver savePhoto;

  /// «Vai all'armadio» alla fine; senza, il pulsante non c'è.
  final VoidCallback? onOpenWardrobe;

  @override
  State<AddScreen> createState() => _AddScreenState();
}

class _AddScreenState extends State<AddScreen> {
  /// Le foto accettate in questo giro, nell'ordine in cui si controllano.
  final List<_Upload> _batch = [];
  final List<_Upload> _queue = [];
  bool _running = false;
  bool _picking = false;
  bool _loadingWardrobeCount = false;
  int? _wardrobeCount;
  int _next = 0;

  _Step _step = _Step.photo;

  /// Indice in [_batch] del capo che si sta controllando.
  int _current = 0;

  /// Salvataggio o eliminazione in corso.
  bool _busy = false;
  String? _error;

  /// Dati del capo corrente come li sta correggendo l'utente (categoria, stile, stagioni; i campi di
  /// testo stanno nei controller).
  Item? _draft;

  /// L'utente ha scelto il calore a mano: il valore suggerito non lo sovrascrive più.
  bool _warmthTouched = false;
  final _name = TextEditingController();
  final _subcategory = TextEditingController();
  final _colors = TextEditingController();
  final _material = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadingWardrobeCount && _wardrobeCount == null) {
      _loadingWardrobeCount = true;
      _loadWardrobeCount();
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _subcategory, _colors, _material]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadWardrobeCount() async {
    final repository = WardrobeScope.of(context);
    try {
      final items = await repository.listItems();
      if (mounted) setState(() => _wardrobeCount = items.length);
    } catch (_) {
      // Mantieni visibili i consigli se il conteggio non è disponibile.
    }
  }

  _Upload? get _currentUpload => _step == _Step.review && _current < _batch.length ? _batch[_current] : null;

  List<_Upload> get _confirmed => [for (final u in _batch) if (u.confirmed && !u.discarded) u];

  /// Riempie l'editor con i dati del capo. Mai dentro build.
  void _fill(Item i) {
    _draft = i;
    _warmthTouched = false;
    _name.text = i.name;
    _subcategory.text = i.subcategory;
    _colors.text = i.colors.join(', ');
    _material.text = i.material;
  }

  /// Ogni modifica ricostruisce la schermata: anche «Salva», che si disattiva con il nome vuoto.
  /// Finché l'utente non tocca il calore, lo propone [suggestedWarmth] dalla categoria e dal tipo
  /// (il testo del tipo sta nel controller, già aggiornato quando arriva la modifica).
  void _edit(Item d) => setState(
      () => _draft = _warmthTouched ? d : d.copyWith(warmth: suggestedWarmth(d.category, _subcategory.text)));

  /// L'utente ha scelto il calore: resta quello, anche se poi cambia categoria o tipo.
  void _setWarmth(int warmth) => setState(() {
        _warmthTouched = true;
        _draft = _draft?.copyWith(warmth: warmth);
      });

  /// Passa al capo successivo; finita la coda, «Fatto» se ne resta almeno uno, altrimenti di nuovo «Foto».
  /// Da chiamare dentro setState.
  void _advance() {
    _error = null;
    _draft = null;
    final next = _current + 1;
    if (next < _batch.length) {
      _current = next;
      final u = _batch[next];
      final item = u.item;
      if (u.status == _Status.done && item != null) _fill(item);
      return;
    }
    if (_confirmed.isNotEmpty) {
      _step = _Step.done;
    } else {
      _reset();
    }
  }

  /// Torna al passo «Foto» con un giro nuovo. Da chiamare dentro setState.
  void _reset() {
    _batch.clear();
    _queue.clear();
    _current = 0;
    _step = _Step.photo;
    _draft = null;
    _error = null;
  }

  Future<void> _pick({required bool camera}) async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      List<Uint8List> photos;
      try {
        photos = await widget.photos(camera: camera);
      } on PhotoFormatException {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(_unreadablePhoto)));
        return;
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(camera ? 'Fotocamera non disponibile.' : 'Galleria non disponibile.')));
        return;
      }
      if (photos.isEmpty || !mounted) return;

      final accepted = <_Photo>[];
      for (final photo in photos) {
        final reviewed = await _reviewPhoto(photo, camera: camera);
        if (!mounted) return;
        if (reviewed != null) accepted.add(reviewed);
      }
      if (accepted.isEmpty) return;
      final added = [for (final p in accepted) _Upload(_next++, p.bytes, p.dominantColor)];
      setState(() {
        _current = _batch.length;
        _batch.addAll(added);
        _step = _Step.review;
        _error = null;
      });
      _queue.addAll(added);
      _drain();
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  /// Le foto sotto soglia non vengono caricate senza una scelta esplicita dell'utente.
  /// Restituisce anche il colore segnaposto, calcolato dagli stessi pixel del controllo.
  Future<_Photo?> _reviewPhoto(Uint8List initial, {required bool camera}) async {
    var photo = initial;
    while (mounted) {
      PhotoQualityResult quality;
      try {
        quality = await widget.checkQuality(photo);
      } on FormatException {
        // analyzePhotoQuality lancia FormatException quando non riesce a leggere i pixel.
        if (!mounted) return null;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(_unreadablePhoto)));
        return null;
      } catch (_) {
        // Il controllo della qualità non è riuscito: la foto, già ripulita, prosegue senza colore segnaposto.
        return (bytes: photo, dominantColor: null);
      }
      // L'analisi è asincrona: la schermata può essere stata chiusa nel frattempo.
      if (!mounted) return null;
      if (quality.isGood) return (bytes: photo, dominantColor: quality.dominantColor);
      final decision = await showDialog<_PhotoDecision>(
        context: context,
        animationStyle: reducedMotionStyle(context),
        builder: (context) => AlertDialog(
          title: const Text('Foto da migliorare'),
          content: Text('${quality.issues.join(', ')}: rifarla?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, _PhotoDecision.discard),
              child: const Text('Scarta foto'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, _PhotoDecision.retry),
              child: const Text('Rifai'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, _PhotoDecision.useAnyway),
              child: const Text('Usa comunque'),
            ),
          ],
        ),
      );
      switch (decision) {
        case _PhotoDecision.useAnyway:
          return (bytes: photo, dominantColor: quality.dominantColor);
        case _PhotoDecision.retry:
          try {
            final replacements = await widget.photos(camera: camera);
            if (replacements.isEmpty) return null;
            photo = replacements.first;
          } on PhotoFormatException {
            if (!mounted) return null;
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(_unreadablePhoto)));
            return null;
          } catch (_) {
            if (!mounted) return null;
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(camera ? 'Fotocamera non disponibile.' : 'Galleria non disponibile.')));
            return null;
          }
        case _PhotoDecision.discard:
        case null:
          return null;
      }
    }
    return null;
  }

  /// Una foto alla volta: a ogni foto in coda si prepara un capo vuoto in memoria, da compilare. Non si
  /// scrive nulla: il capo entra nell'armadio solo con «Salva». (L'AI sul telefono, più avanti, riempirà
  /// qui i dati e potrà metterci qualche secondo per capo.)
  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    while (_queue.isNotEmpty) {
      if (!mounted) break;
      final u = _queue.removeAt(0);
      setState(() => u.status = _Status.analyzing);
      u
        ..item = _blankItem(dominantColor: u.dominantColor)
        ..status = _Status.done;
      if (!mounted) break;
      setState(() {
        // Il capo che l'utente sta guardando è pronto: l'editor si riempie.
        final item = u.item;
        if (u.status == _Status.done && item != null && identical(u, _currentUpload)) _fill(item);
      });
    }
    _running = false;
  }

  /// «Salva» / «Salva e continua»: scrive la foto nella cartella delle foto e poi il capo nel database.
  /// Se il database fallisce la foto appena scritta si cancella, così non resta un file orfano.
  /// Con il nome vuoto il pulsante è disattivato; durante il salvataggio un secondo tocco non fa nulla.
  Future<void> _save() async {
    final u = _currentUpload;
    final item = u?.item;
    final draft = _draft;
    if (u == null || item == null || draft == null || _busy || _name.text.trim().isEmpty) return;
    final repository = WardrobeScope.of(context);
    final edited = draft.copyWith(
      name: _name.text.trim(),
      subcategory: _subcategory.text.trim(),
      colors: _splitList(_colors.text),
      material: _material.text.trim(),
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    String? photoPath;
    // Il primo capo dell'armadio: solo se il conteggio è stato letto ed è proprio 0.
    final firstItem = _wardrobeCount == 0;
    try {
      photoPath = await widget.savePhoto(u.bytes, id: edited.id);
      await repository.saveItem(edited, imagePath: photoPath);
      if (!mounted) return;
      if (firstItem) {
        showFirstItemParty(context);
        lightHaptic(context);
      }
      setState(() {
        u
          ..item = edited.copyWith(imageUrl: photoPath)
          ..confirmed = true;
        _wardrobeCount = (_wardrobeCount ?? 0) + 1;
        _busy = false;
        _advance();
      });
    } catch (_) {
      if (photoPath != null) {
        try {
          await File(photoPath).delete();
        } catch (_) {
          // La foto può essere già sparita: il capo non è stato salvato, non c'è altro da fare.
        }
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Salvataggio non riuscito. Riprova.';
      });
    }
  }

  /// «Scarta capo»: la foto non è mai stata scritta, quindi non si cancella nulla.
  Future<void> _discard() async {
    final u = _currentUpload;
    if (u == null || u.item == null || _busy) return;
    final ok = await showDialog<bool>(
      context: context,
      animationStyle: reducedMotionStyle(context),
      builder: (c) => AlertDialog(
        title: const Text('Scartare la foto?'),
        content: const Text('La foto non verrà salvata nell\'armadio.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Scarta')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      u.discarded = true;
      _advance();
    });
  }

  void _openWardrobe() {
    final open = widget.onOpenWardrobe;
    if (open == null) return;
    setState(_reset);
    open();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = _step == _Step.review ? _error : null;
    final body = switch (_step) {
      _Step.photo => _photoBody(theme),
      _Step.review => _reviewBody(theme),
      _Step.done => _doneBody(theme),
    };
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StepHeader(step: _step),
          Expanded(
            child: ListView(
              // Un capo nuovo o un passo nuovo ricominciano dall'alto.
              key: ValueKey((_step, _current)),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: body,
            ),
          ),
          // L'errore di salvataggio o eliminazione sta sopra i pulsanti, sempre visibile:
          // in fondo al modulo potrebbe restare fuori dallo schermo.
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Semantics(
                liveRegion: true,
                child: Text(error, style: TextStyle(color: theme.colorScheme.error)),
              ),
            ),
          _footer(),
        ],
      ),
    );
  }

  List<Widget> _photoBody(ThemeData theme) {
    final muted = theme.colorScheme.onSurfaceVariant;
    return [
      Text(
        'Fotografa un capo alla volta su uno sfondo semplice. '
        'Poi compili i dati del capo prima di finire.',
        style: TextStyle(color: muted),
      ),
      if ((_wardrobeCount ?? 0) < 10) ...[
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          color: theme.colorScheme.surfaceContainerHighest,
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Consigli per una buona foto', style: TextStyle(fontWeight: FontWeight.w600)),
              SizedBox(height: 4),
              Text('Usa luce naturale, tieni il capo a fuoco e ben visibile, riempi buona parte dell\'inquadratura e scegli uno sfondo semplice.'),
            ]),
          ),
        ),
      ],
      const SizedBox(height: 16),
      Container(
        height: 200,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(child: Icon(Icons.checkroom_outlined, size: 56, color: muted)),
      ),
    ];
  }

  List<Widget> _reviewBody(ThemeData theme) {
    final u = _currentUpload;
    if (u == null) return const [];
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final item = u.item;
    final draft = _draft;
    return [
      if (_batch.length > 1) ...[
        Text('Capo ${_current + 1} di ${_batch.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
      ],
      Text('Compila i dati del capo.', style: TextStyle(color: muted)),
      const SizedBox(height: 12),
      ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: ColoredBox(
          color: u.dominantColor == null ? scheme.surfaceContainerHighest : Color(u.dominantColor!),
          child: Image.memory(
            u.bytes,
            height: 200,
            fit: BoxFit.contain,
            semanticLabel: 'Foto del capo',
            errorBuilder: (_, _, _) => const SizedBox(
              height: 200,
              child: Center(child: Icon(Icons.broken_image_outlined)),
            ),
          ),
        ),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: u.status == _Status.done && !_busy ? _discard : null,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Scarta capo'),
        ),
      ),
      const SizedBox(height: 8),
      switch (u.status) {
        _Status.queued => Semantics(
            liveRegion: true,
            child: Row(children: [
              Icon(Icons.hourglass_empty, size: 16, color: muted),
              const SizedBox(width: 8),
              Flexible(child: Text('In attesa…', style: TextStyle(color: muted))),
            ]),
          ),
        _Status.analyzing => Semantics(
            liveRegion: true,
            child: const Row(children: [
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 8),
              Flexible(child: Text('Sto preparando la foto…')),
            ]),
          ),
        _Status.done => draft != null && item != null && draft.id == item.id
            ? _ReviewForm(
                key: ValueKey(u.key),
                draft: draft,
                name: _name,
                subcategory: _subcategory,
                colors: _colors,
                material: _material,
                enabled: !_busy,
                onChanged: _edit,
                onWarmthChanged: _setWarmth,
              )
            : const SizedBox.shrink(),
      },
    ];
  }

  /// Rilegge il capo della riga [u] dall'armadio: dati nuovi se c'è ancora, «Eliminato» se non c'è più.
  /// Se la lettura non riesce la riga resta com'era.
  Future<void> _reread(_Upload u) async {
    final item = u.item;
    if (!mounted || item == null) return;
    final repository = WardrobeScope.of(context);
    final Item? fresh;
    try {
      fresh = await repository.getItem(item.id);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() {
      if (fresh == null) {
        u.removed = true;
      } else {
        u.item = fresh;
        u.removed = false;
      }
    });
  }

  /// Apre la scheda del capo di una riga di «Fatto!» e, tornando, aggiorna la riga o la segna eliminata.
  Future<void> _openDone(_Upload u) async {
    final item = u.item;
    if (item == null) return;
    final repository = WardrobeScope.of(context);
    final deleted = await Navigator.of(context)
        .push<DeletedItem>(MaterialPageRoute<DeletedItem>(builder: (_) => ItemScreen(itemId: item.id)));
    if (!mounted) {
      // Senza schermata non c'è «Annulla»: l'eliminazione diventa definitiva.
      if (deleted != null) unawaited(repository.purgeDeleted(deleted));
      return;
    }
    await _reread(u);
    if (deleted == null) return;
    if (mounted) {
      showItemDeletedSnackBar(context, deleted, onRestored: () => _reread(u));
    } else {
      // La schermata è sparita durante la rilettura: niente «Annulla», l'eliminazione diventa definitiva.
      unawaited(repository.purgeDeleted(deleted));
    }
  }

  List<Widget> _doneBody(ThemeData theme) {
    final done = _confirmed;
    final n = done.length;
    return [
      const SizedBox(height: 8),
      Icon(Icons.check_circle, size: 56, color: theme.colorScheme.primary),
      const SizedBox(height: 8),
      Text(
        'Fatto!',
        textAlign: TextAlign.center,
        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 4),
      Text(
        n == 1 ? '1 capo aggiunto all\'armadio' : '$n capi aggiunti all\'armadio',
        textAlign: TextAlign.center,
        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: 16),
      _DoneList(uploads: done, onOpen: _openDone),
    ];
  }

  _ActionFooter _footer() => switch (_step) {
        _Step.photo => _ActionFooter(
            primaryLabel: 'Scatta foto',
            primaryIcon: Icons.photo_camera,
            onPrimary: _picking ? null : () => _pick(camera: true),
            secondaryLabel: 'Dalla galleria',
            secondaryIcon: Icons.add_photo_alternate_outlined,
            onSecondary: _picking ? null : () => _pick(camera: false),
            busy: false,
          ),
        _Step.review => _reviewFooter(),
        _Step.done => _ActionFooter(
            primaryLabel: 'Aggiungi altri capi',
            primaryIcon: Icons.add,
            onPrimary: () => setState(_reset),
            secondaryLabel: widget.onOpenWardrobe == null ? null : 'Vai all\'armadio',
            secondaryIcon: Icons.checkroom_outlined,
            onSecondary: _openWardrobe,
            busy: false,
          ),
      };

  /// Finché il capo è in coda o si prepara le azioni sono disattivate.
  _ActionFooter _reviewFooter() {
    final saveLabel = _current >= _batch.length - 1 ? 'Salva' : 'Salva e continua';
    return switch (_currentUpload?.status ?? _Status.queued) {
      _Status.queued || _Status.analyzing => _ActionFooter(
          primaryLabel: saveLabel,
          primaryIcon: null,
          onPrimary: null,
          secondaryLabel: 'Indietro',
          secondaryIcon: Icons.arrow_back,
          onSecondary: _back,
          busy: false,
        ),
      _Status.done => _ActionFooter(
          primaryLabel: saveLabel,
          primaryIcon: null,
          onPrimary: _name.text.trim().isEmpty ? null : _save,
          secondaryLabel: 'Indietro',
          secondaryIcon: Icons.arrow_back,
          onSecondary: _back,
          busy: _busy,
        ),
    };
  }

  /// «Indietro»: dal passo 2 si torna alle foto, dopo conferma. Non scrive né cancella nulla: le foto
  /// non ancora salvate di questo giro si perdono, i capi già salvati restano nell'armadio.
  Future<void> _back() async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      animationStyle: reducedMotionStyle(context),
      builder: (c) => AlertDialog(
        title: const Text('Tornare alle foto?'),
        content: const Text(
            'Le foto non ancora salvate di questo giro non verranno aggiunte. I capi già salvati restano nell\'armadio.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Torna alle foto')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(_reset);
  }
}

/// Tre segmenti uguali e il testo «Passo N di 3»: il passo corrente si vede senza animazioni. Per i lettori
/// di schermo è un'unica etichetta, annunciata quando cambia.
class AddFlowProgress extends StatelessWidget {
  const AddFlowProgress({super.key, required this.step}) : assert(step >= 0 && step < 3);

  /// Passo corrente da 0 (Foto) a 2 (Salva: capi salvati).
  final int step;

  static const _titles = ['Foto', 'Controlla i dati', 'Salva'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = _titles[step];
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Passo ${step + 1} di 3: $title',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: i <= step ? scheme.primary : scheme.outline,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 8),
            Text('Passo ${step + 1} di 3 · $title', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.step});
  final _Step step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Aggiungi capi', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          AddFlowProgress(step: step.index),
        ],
      ),
    );
  }
}

/// Editor compatto dei dati del capo. Fantasia e tag restano nella scheda del capo.
class _ReviewForm extends StatelessWidget {
  const _ReviewForm({
    super.key,
    required this.draft,
    required this.name,
    required this.subcategory,
    required this.colors,
    required this.material,
    required this.enabled,
    required this.onChanged,
    required this.onWarmthChanged,
  });
  final Item draft;
  final TextEditingController name;
  final TextEditingController subcategory;
  final TextEditingController colors;
  final TextEditingController material;

  /// false mentre si salva o si elimina.
  final bool enabled;

  /// Riceve la bozza aggiornata a ogni modifica (anche dei campi di testo, che stanno nei controller).
  final ValueChanged<Item> onChanged;

  /// L'utente ha scelto il calore: da qui in poi non si aggiorna più da solo.
  final ValueChanged<int> onWarmthChanged;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // Un valore che non è fra le voci farebbe fallire il menu: diventa «nessuna scelta».
    final category = categoryLabels.containsKey(draft.category) ? draft.category : null;
    final formality = formalityLabels.containsKey(draft.formality) ? draft.formality : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Field(
          'Nome',
          TextField(
            controller: name,
            enabled: enabled,
            decoration: InputDecoration(
              errorText: name.text.trim().isEmpty ? 'Il nome non può essere vuoto.' : null,
            ),
            onChanged: (_) => onChanged(draft),
          ),
        ),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: _Field(
              'Categoria',
              DropdownButtonFormField<String>(
                initialValue: category,
                isExpanded: true,
                items: [
                  for (final e in categoryLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: enabled
                    ? (v) {
                        if (v != null) onChanged(draft.copyWith(category: v));
                      }
                    : null,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _Field(
                'Tipo', TextField(controller: subcategory, enabled: enabled, onChanged: (_) => onChanged(draft))),
          ),
        ]),
        _Field('Colori (separati da virgola)',
            TextField(controller: colors, enabled: enabled, onChanged: (_) => onChanged(draft))),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: _Field(
                'Materiale', TextField(controller: material, enabled: enabled, onChanged: (_) => onChanged(draft))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _Field(
              'Stile',
              DropdownButtonFormField<String>(
                initialValue: formality,
                isExpanded: true,
                items: [
                  for (final e in formalityLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: enabled
                    ? (v) {
                        if (v != null) onChanged(draft.copyWith(formality: v));
                      }
                    : null,
              ),
            ),
          ),
        ]),
        _Field(
          'Stagioni',
          group: true,
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in seasonLabels.entries)
              FilterChip(
                label: Text(e.value),
                selected: draft.seasons.contains(e.key),
                onSelected: enabled
                    ? (on) => onChanged(draft.copyWith(
                        seasons: on ? [...draft.seasons, e.key] : draft.seasons.where((s) => s != e.key).toList()))
                    : null,
              ),
          ]),
        ),
        _Field(
          'Calore',
          group: true,
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              for (var w = 1; w <= 5; w++)
                ButtonSegment<int>(value: w, label: Text('$w'), tooltip: 'Calore $w su 5'),
            ],
            selected: {draft.warmth.clamp(1, 5)},
            onSelectionChanged: enabled ? (s) => onWarmthChanged(s.first) : null,
          ),
        ),
        Text('Calore: 1 molto leggero, 5 molto pesante. Si imposta da solo in base al tipo di capo, finché non lo cambi tu.',
            style: TextStyle(fontSize: 12, color: muted)),
        const SizedBox(height: 4),
        Text('Fantasia e tag si cambiano dalla scheda del capo, nell\'armadio.',
            style: TextStyle(fontSize: 12, color: muted)),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Etichetta sopra un campo. Per TalkBack l'etichetta si unisce al campo, che viene letto con il suo nome.
/// In un gruppo di controlli ([group], le stagioni) si unirebbero tutti in uno: l'etichetta resta un testo
/// a sé, letto subito prima dei controlli, ognuno selezionabile da solo.
class _Field extends StatelessWidget {
  const _Field(this.label, this.child, {this.group = false});
  final String label;
  final Widget child;
  final bool group;

  @override
  Widget build(BuildContext context) {
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(),
            // Letta in maiuscolo verrebbe sillabata: al lettore di schermo va l'etichetta normale.
            semanticsLabel: label,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.6,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 6),
        child,
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: group
          ? Semantics(container: true, explicitChildNodes: true, child: column)
          : MergeSemantics(child: column),
    );
  }
}

/// Pulsanti fissi in fondo alla schermata, sopra la tastiera: l'azione principale a destra.
class _ActionFooter extends StatelessWidget {
  const _ActionFooter({
    required this.primaryLabel,
    required this.primaryIcon,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.secondaryIcon,
    required this.onSecondary,
    required this.busy,
  });
  final String primaryLabel;
  final IconData? primaryIcon;

  /// null: pulsante disattivato.
  final VoidCallback? onPrimary;

  /// null: un solo pulsante.
  final String? secondaryLabel;
  final IconData? secondaryIcon;
  final VoidCallback? onSecondary;

  /// Operazione in corso: pulsanti disattivati e rotellina al posto del testo principale.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final secondary = secondaryLabel;
    final Widget primary = busy
        ? const FilledButton(
            onPressed: null,
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: 'Attendi'),
            ),
          )
        : FilledButton.icon(
            onPressed: onPrimary,
            icon: primaryIcon == null ? null : Icon(primaryIcon),
            label: Text(primaryLabel),
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outline)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(children: [
          if (secondary != null) ...[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy ? null : onSecondary,
                icon: secondaryIcon == null ? null : Icon(secondaryIcon),
                label: Text(secondary),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(child: primary),
        ]),
      ),
    );
  }
}

/// I capi tenuti in questo giro; un tocco apre la scheda del capo.
class _DoneList extends StatelessWidget {
  const _DoneList({required this.uploads, required this.onOpen});
  final List<_Upload> uploads;
  final void Function(_Upload) onOpen;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final u in uploads) _UploadTile(u: u, onOpen: onOpen)],
      );
}

class _UploadTile extends StatelessWidget {
  const _UploadTile({required this.u, required this.onOpen});
  final _Upload u;
  final void Function(_Upload) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final item = u.item;
    // Il colore segnaposto del capo (rimesso dopo ogni salvataggio); prima del caricamento quello della foto.
    final argb = item != null ? item.dominantColor : u.dominantColor;
    Widget body;
    switch (u.status) {
      case _Status.queued:
        body = Text('In coda…', style: TextStyle(color: muted));
      case _Status.analyzing:
        body = const Row(children: [
          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 8),
          Flexible(child: Text('Sto preparando la foto…')),
        ]);
      case _Status.done:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.check_circle, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(item!.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
              ),
            ]),
            if (u.removed)
              Text('Eliminato dall\'armadio',
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: muted))
            else
              Text('${categoryLabel(item.category)} · ${item.colors.join(', ')}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: muted)),
            const SizedBox(height: 4),
            Wrap(spacing: 4, runSpacing: 4, children: [
              for (final t in u.removed ? const <String>[] : item.tags.take(4))
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(t, style: const TextStyle(fontSize: 11)),
                ),
            ]),
          ],
        );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: item == null || u.removed ? null : () => onOpen(u),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: argb == null ? theme.colorScheme.surfaceContainerHighest : Color(argb),
                  child: Image.memory(
                    u.bytes,
                    width: 80,
                    height: 80,
                    fit: BoxFit.cover,
                    semanticLabel: item == null ? 'Foto del capo' : 'Foto: ${itemPhotoDescription(item)}',
                    errorBuilder: (_, _, _) => const SizedBox(
                      width: 80,
                      height: 80,
                      child: Icon(Icons.broken_image_outlined),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}
